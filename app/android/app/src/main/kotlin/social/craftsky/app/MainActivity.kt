package social.craftsky.app

import androidx.browser.auth.AuthTabIntent
import androidx.browser.customtabs.CustomTabsClient
import android.app.NotificationChannel
import android.app.NotificationManager
import android.graphics.Bitmap
import android.media.AudioAttributes
import android.media.MediaMetadataRetriever
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryPurchasesParams
import android.os.Handler
import android.os.Looper
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import kotlin.math.roundToInt

class MainActivity : FlutterFragmentActivity() {
    private var authReply: MethodChannel.Result? = null
    private var authAttempt: AuthAttempt? = null
    private lateinit var authChannel: MethodChannel
    private val authRoutes = AuthRouteBuffer(
        navigate = { flutterEngine?.navigationChannel?.pushRouteInformation(it) },
        recover = { attempt, outcome ->
            authChannel.invokeMethod("restoredOutcome", mapOf(
                "attempt" to attempt.id, "purpose" to attempt.purpose, "outcome" to outcome,
            ))
        },
    )
    private val authHost = "app.craftsky.social"

    private fun authBrowser(): String? = runCatching {
        CustomTabsClient.getPackageName(this, emptyList())?.takeIf {
            CustomTabsClient.isAuthTabSupported(this, it)
        }
    }.getOrNull()

    private val authLauncher = AuthTabIntent.registerActivityResultLauncher(this) { response ->
        val attempt = authAttempt ?: return@registerActivityResultLauncher
        val reply = authReply
        authReply = null
        authAttempt = null
        val route = response.resultUri?.takeIf {
            response.resultCode == AuthTabIntent.RESULT_OK &&
                it.scheme == "https" && it.encodedAuthority == authHost &&
                it.encodedPath == attempt.path && it.fragment == null
        }
        authRoutes.finish(
            attempt, route?.toString(),
            cancelled = response.resultCode == AuthTabIntent.RESULT_CANCELED,
            reply = reply?.let { it::success },
        )
    }

    override fun onSaveInstanceState(outState: Bundle) {
        authAttempt?.save(outState::putString)
        super.onSaveInstanceState(outState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        authChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "social.craftsky/authentication")
        authChannel
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "routerReady" -> {
                        authRoutes.routerReady()
                        result.success(null)
                    }
                    "supported" -> result.success(authBrowser() != null)
                    "start" -> {
                        val browser = authBrowser()
                        val path = call.argument<String>("path")
                        val uri = call.argument<String>("url")?.let(Uri::parse)
                        val id = call.argument<String>("attempt")
                        val purpose = call.argument<String>("purpose")
                        if (browser == null || authAttempt != null || uri == null ||
                            id.isNullOrBlank() || purpose.isNullOrBlank() ||
                            uri.scheme != "https" || uri.host.isNullOrEmpty() ||
                            (path != "/auth/complete" && path != "/account-deletion/reauth-complete")) {
                            result.success("failed")
                            return@setMethodCallHandler
                        }
                        authAttempt = AuthAttempt(path, purpose, id)
                        authReply = result
                        try {
                            val tab = AuthTabIntent.Builder().build()
                            tab.intent.setPackage(browser)
                            tab.launch(authLauncher, uri, authHost, path)
                        } catch (_: RuntimeException) {
                            authAttempt = null
                            authReply = null
                            result.success("failed")
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "social.craftsky/store_ownership")
            .setMethodCallHandler { call, result ->
                if (call.method != "check") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val appUserId = call.argument<String>("appUserId")
                if (appUserId.isNullOrBlank()) {
                    result.success(mapOf("status" to "unverified", "reason" to "missingAccount"))
                    return@setMethodCallHandler
                }
                checkStoreOwnership(appUserId, result)
            }

        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            "social.craftsky/local_video",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            when (call.method) {
                "probe" -> {
                    if (path.isNullOrEmpty()) {
                        result.error("invalid_video_path", "Video path required", null)
                        return@setMethodCallHandler
                    }
                    try {
                        result.success(probeLocalVideo(path))
                    } catch (error: LocalVideoProbeException) {
                        result.error(error.code, "Unable to prepare local video", null)
                    } catch (_: Exception) {
                        result.error("video_probe_failed", "Unable to prepare local video", null)
                    }
                }
                "midpointFrame" -> {
                    val timeUs = call.argument<Number>("timeUs")?.toLong()
                    val bytes = if (path.isNullOrEmpty() || timeUs == null || timeUs < 0) {
                        null
                    } else {
                        runCatching {
                            withVideoRetriever(Uri.parse(path)) { readThumbnailFrame(it, timeUs) }
                        }.getOrNull()
                    }
                    result.success(bytes)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun probeLocalVideo(path: String): Map<String, Any> {
        val uri = if (path.startsWith("/")) Uri.fromFile(File(path)) else Uri.parse(path)
        if (uri.scheme != "file" && uri.scheme != "content") {
            throw LocalVideoProbeException("invalid_video_path")
        }
        return withVideoRetriever(uri) { retriever ->
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
                ?.toIntOrNull()
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
                ?.toIntOrNull()
            if (width == null || width <= 0 || height == null || height <= 0) {
                throw LocalVideoProbeException("video_metadata_unavailable")
            }
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
            val rotated = rotation == "90" || rotation == "270"
            val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
            val poster = readThumbnailFrame(
                retriever, 0, maxSize = 1280, option = MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
            ) ?: throw LocalVideoProbeException("video_poster_unavailable")
            buildMap {
                put("width", if (rotated) height else width)
                put("height", if (rotated) width else height)
                put("posterBytes", poster)
                if (durationMs != null && durationMs > 0) put("durationMs", durationMs)
            }
        }
    }

    private class LocalVideoProbeException(val code: String) : Exception()

    private fun <T> withVideoRetriever(uri: Uri, read: (MediaMetadataRetriever) -> T): T {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(applicationContext, uri)
            return read(retriever)
        } finally {
            retriever.release()
        }
    }

    private fun readThumbnailFrame(
        retriever: MediaMetadataRetriever,
        timeUs: Long,
        maxSize: Int = 640,
        option: Int = MediaMetadataRetriever.OPTION_CLOSEST,
    ): ByteArray? {
        val frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            retriever.getScaledFrameAtTime(timeUs, option, maxSize, maxSize)
        } else {
            retriever.getFrameAtTime(timeUs, option)
        } ?: return null
        try {
            val scale = minOf(1.0, maxSize.toDouble() / maxOf(frame.width, frame.height))
            val preview = if (scale < 1.0) {
                Bitmap.createScaledBitmap(
                    frame,
                    (frame.width * scale).roundToInt().coerceAtLeast(1),
                    (frame.height * scale).roundToInt().coerceAtLeast(1),
                    true,
                )
            } else {
                frame
            }
            try {
                val output = ByteArrayOutputStream()
                return if (preview.compress(Bitmap.CompressFormat.JPEG, 85, output)) {
                    output.toByteArray()
                } else {
                    null
                }
            } finally {
                if (preview !== frame) preview.recycle()
            }
        } finally {
            frame.recycle()
        }
    }

    private fun checkStoreOwnership(appUserId: String, result: MethodChannel.Result) {
        // RevenueCat Android 10.26.0 sets the SHA-256 app user ID as Google's
        // obfuscatedAccountId. The store query is read-only and never posts a receipt.
        val expected = MessageDigest.getInstance("SHA-256")
            .digest(appUserId.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        val main = Handler(Looper.getMainLooper())
        var completed = false
        val queryStarted = java.util.concurrent.atomic.AtomicBoolean(false)
        lateinit var client: BillingClient
        val timeout = Runnable {
            if (!completed) {
                completed = true
                client.endConnection()
                val reason = if (queryStarted.get()) "queryTimeout" else "setupTimeout"
                result.success(mapOf("status" to "unverified", "reason" to reason))
            }
        }
        fun finish(status: String, ownerHash: String? = null, hasActiveSubscription: Boolean? = null, reason: String? = null) {
            main.post {
                if (!completed) {
                    completed = true
                    main.removeCallbacks(timeout)
                    client.endConnection()
                    result.success(mapOf(
                        "status" to status,
                        "reason" to reason,
                        "ownerHash" to ownerHash,
                        "hasActiveSubscription" to hasActiveSubscription
                    ))
                }
            }
        }
        client = BillingClient.newBuilder(applicationContext)
            .setListener { _, _ -> }
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .build()
        main.postDelayed(timeout, 12_000)
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingServiceDisconnected() = finish("unverified", reason = "disconnected")
            override fun onBillingSetupFinished(billingResult: BillingResult) {
                if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                    finish("unverified", reason = "setup")
                    return
                }
                queryStarted.set(true)
                client.queryPurchasesAsync(
                    QueryPurchasesParams.newBuilder()
                        .setProductType(BillingClient.ProductType.SUBS)
                        .includeSuspendedSubscriptions(true)
                        .build()
                ) { queryResult, purchases ->
                    if (queryResult.responseCode != BillingClient.BillingResponseCode.OK) {
                        finish("unverified", reason = "query")
                    } else if (purchases.any { it.purchaseState != Purchase.PurchaseState.PURCHASED }) {
                        // A pending payment must resolve before another plan can be bought.
                        finish("unverified", reason = "pending")
                    } else if (purchases.any { it.accountIdentifiers?.obfuscatedAccountId.isNullOrBlank() }) {
                        finish("unverified", reason = "missingIdentity")
                    } else if (purchases.any { it.accountIdentifiers?.obfuscatedAccountId != expected }) {
                        finish("conflict", purchases.first { it.accountIdentifiers?.obfuscatedAccountId != expected }.accountIdentifiers?.obfuscatedAccountId)
                    } else {
                        finish("allowed", hasActiveSubscription = purchases.isNotEmpty())
                    }
                }
            }
        })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        authAttempt = savedInstanceState?.let { AuthAttempt.restore(it::getString) }
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .build()
            val channel = NotificationChannel(
                getString(R.string.default_notification_channel_id),
                getString(R.string.default_notification_channel_name),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                setSound(sound, audioAttributes)
                enableVibration(true)
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }
}
