import org.gradle.api.file.FileSystemOperations
import javax.inject.Inject

// Pixel 9a stalls on a seek from STATE_ENDED (flutter/flutter#170737).
// Remove this script and its settings hook once upstream handles both replay
// and a nonzero seek after completion. Never write to the shared pub cache.
abstract class ReplayFiles {
    @get:Inject abstract val fs: FileSystemOperations
}

val review = "Review the CraftSky replay patch in android/gradle/video-replay (flutter/flutter#170737)."
val plugin = checkNotNull(findProject(":video_player_android")) {
    "Flutter did not register video_player_android. Run flutter pub get. $review"
}
val original = plugin.projectDir
val version = original.parentFile.resolve("pubspec.yaml").useLines { lines ->
    lines.firstOrNull { it.startsWith("version:") }?.substringAfter(':')?.trim()
}
val player = "src/main/kotlin/io/flutter/plugins/videoplayer/VideoPlayer.kt"
val seek = "    exoPlayer.seekTo(position)"
check(version == "2.13.0") { "Expected video_player_android 2.13.0, found $version. $review" }
val lines = original.resolve(player).takeIf { it.isFile }?.readLines().orEmpty()
check(lines.count { it == seek } == 1 &&
    lines.joinToString("\n").contains("  override fun seekTo(position: Long) {\n$seek\n  }")) {
    "Unexpected video_player_android seekTo implementation. $review"
}

val replacement = """
    if (exoPlayer.playbackState == Player.STATE_ENDED && position < exoPlayer.duration) {
      exoPlayer.stop()
      if (position == 0L) exoPlayer.seekToDefaultPosition() else exoPlayer.seekTo(position)
      exoPlayer.prepare()
      return
    }
$seek""".trimStart('\n')

val patched = settingsDir.resolve(".gradle/craftsky/video_player_android")
extensions.create("replayFiles", ReplayFiles::class.java).fs.sync {
    from(original) {
        include("src/**", "build.gradle.kts", "lint-baseline.xml")
        filesMatching(player) {
            filter { line: String -> if (line == seek) replacement else line }
        }
    }
    from(settingsDir.resolve("gradle/video-replay/ReplaySeekTest.java")) {
        into("src/test/java/io/flutter/plugins/videoplayer")
    }
    into(patched)
}
plugin.projectDir = patched
