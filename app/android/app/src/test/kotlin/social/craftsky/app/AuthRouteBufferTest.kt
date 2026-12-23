package social.craftsky.app

import org.junit.Assert.assertEquals
import org.junit.Test

class AuthRouteBufferTest {
    @Test fun restoredResultWaitsForRouterAndDrainsOnce() {
        val routes = mutableListOf<String>()
        val buffer = AuthRouteBuffer { routes.add(it) }
        buffer.offer("cold")
        assertEquals(emptyList<String>(), routes)
        buffer.routerReady()
        buffer.routerReady()
        buffer.offer("warm")
        assertEquals(listOf("cold", "warm"), routes)
    }
}
