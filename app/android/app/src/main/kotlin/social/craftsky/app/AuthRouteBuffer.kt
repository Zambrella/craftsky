package social.craftsky.app

// Only these identifiers survive recreation. Never save the URL or proof.
internal data class AuthAttempt(val path: String, val purpose: String, val id: String) {
    fun save(write: (String, String) -> Unit) {
        write("authPath", path)
        write("authPurpose", purpose)
        write("authAttempt", id)
    }

    companion object {
        fun restore(read: (String) -> String?): AuthAttempt? {
            return AuthAttempt(
                read("authPath") ?: return null,
                read("authPurpose") ?: return null,
                read("authAttempt") ?: return null,
            )
        }
    }
}

// A restored Activity may receive its result before MaterialApp.router mounts.
internal class AuthRouteBuffer(
    private val navigate: (String) -> Unit,
    private val recover: (AuthAttempt, String) -> Unit,
) {
    private var ready = false
    private var pending: (() -> Unit)? = null

    fun finish(attempt: AuthAttempt, route: String?, cancelled: Boolean, reply: ((String) -> Unit)?) {
        val outcome = when {
            route != null -> "completed"
            cancelled -> "cancelled"
            else -> "failed"
        }
        reply?.invoke(outcome)
        if (route != null) offer { navigate(route) }
        else if (reply == null) offer { recover(attempt, outcome) }
    }

    private fun offer(action: () -> Unit) {
        if (ready) action() else pending = action
    }

    fun routerReady() {
        ready = true
        val action = pending ?: return
        pending = null
        action()
    }
}
