package social.craftsky.app

import org.junit.Assert.assertEquals
import org.junit.Test

class AuthRouteBufferTest {
    private val attempt = AuthAttempt("/account-deletion/reauth-complete", "deletion", "original-job")
    private val events = mutableListOf<String>()
    private val buffer = AuthRouteBuffer({ events.add(it) }) { restored, outcome ->
        assertEquals(attempt, restored)
        events.add(outcome)
    }

    @Test fun restoredResultWaitsForRouterAndDrainsOnce() {
        buffer.finish(attempt, "cold", false, null)
        assertEquals(emptyList<String>(), events)
        buffer.routerReady()
        buffer.routerReady()
        buffer.finish(attempt, "warm", false, null)
        assertEquals(listOf("cold", "warm"), events)
    }

    @Test fun recreatedActivityCancelsOriginalJobWithoutMethodReply() {
        val saved = mutableMapOf<String, String>()
        attempt.save { key, value -> saved[key] = value }
        val restored = requireNotNull(AuthAttempt.restore(saved::get))
        buffer.finish(restored, null, true, null)
        assertEquals(emptyList<String>(), events)
        buffer.routerReady()
        buffer.routerReady()
        assertEquals(listOf("cancelled"), events)
    }

    @Test fun restoredFailureAfterStartupAndLiveCancellationEachDeliverOnce() {
        buffer.routerReady()
        buffer.finish(attempt, null, false, null)
        buffer.finish(attempt, null, true) { events.add("reply:$it") }
        assertEquals(listOf("failed", "reply:cancelled"), events)
    }
}
