package social.craftsky.app

// A restored Activity may get its result before MaterialApp.router mounts.
// The callback capability must never enter savedInstanceState.
internal class AuthRouteBuffer(private val deliver: (String) -> Unit) {
    private var ready = false
    private var pending: String? = null

    fun offer(route: String) {
        if (ready) deliver(route) else pending = route
    }

    fun routerReady() {
        ready = true
        val route = pending ?: return
        pending = null
        deliver(route)
    }
}
