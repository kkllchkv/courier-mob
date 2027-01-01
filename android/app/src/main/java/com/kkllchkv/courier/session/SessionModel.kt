package com.kkllchkv.courier.session

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.kkllchkv.courier.api.ApiClient
import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.api.Order
import com.kkllchkv.courier.outbox.PendingAction

/** Nobody is signed in any more, so the answer has no one to go to. */
class SignedOutException : Exception()

/**
 * Who is signed in. Screens get data only through it, so an expired token ends the session everywhere.
 * Used on the main thread only.
 */
class SessionModel(
    val api: ApiClient,
    private val store: SessionStore,
    reset: Boolean = false,
    private val log: (String, Throwable) -> Unit = { _, _ -> },
) {
    var session: Session? by mutableStateOf(null)
        private set

    /** Why the courier was signed out, shown on the login screen. */
    var notice: String? by mutableStateOf(null)
        private set

    init {
        if (reset) clearStore()
        val saved = try {
            store.load()
        } catch (e: Exception) {
            log("cannot read the saved session", e)
            null
        }
        if (saved != null && saved.baseUrl != api.baseUrl) clearStore() else session = saved
    }

    suspend fun logIn(login: String, password: String) {
        val result = api.login(login, password)
        val new = Session(result.accessToken, result.courier, api.baseUrl)
        try {
            store.save(new)
        } catch (e: Exception) {
            // The courier can still work, but will have to sign in after a restart.
            log("cannot save the session", e)
        }
        notice = null
        session = new
    }

    /** Clears the token first: signing out must work without a connection. */
    suspend fun logOut() {
        val token = session?.token ?: return
        session = null
        notice = null
        clearStore()
        try {
            api.logout(token)
        } catch (_: ApiError) {
            // The phone has already forgotten the token.
        }
    }

    suspend fun orders(): List<Order> = authorized { api.orders(it) }

    suspend fun order(id: String): Order = authorized { api.order(id, it) }

    suspend fun changeStatus(action: PendingAction): Order = authorized { api.changeStatus(action, it) }

    suspend fun uploadPhoto(jpeg: ByteArray, orderId: String): Order =
        authorized { api.uploadPhoto(jpeg, orderId, it) }

    private suspend fun <T> authorized(call: suspend (String) -> T): T {
        val token = session?.token ?: throw SignedOutException()
        try {
            return call(token)
        } catch (e: ApiError) {
            // A late answer to an old token must not end a newer session.
            if (e.endsSession && session?.token == token) {
                session = null
                notice = e.text
                clearStore()
            }
            throw e
        }
    }

    private fun clearStore() {
        try {
            store.clear()
        } catch (e: Exception) {
            log("cannot clear the session", e)
        }
    }
}
