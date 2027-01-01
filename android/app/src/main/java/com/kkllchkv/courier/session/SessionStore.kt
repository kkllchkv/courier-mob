package com.kkllchkv.courier.session

import com.kkllchkv.courier.api.Courier
import kotlinx.serialization.Serializable

@Serializable
data class Session(
    val token: String,
    val courier: Courier,
    /** A token is sent only to the server that issued it. */
    val baseUrl: String,
) {
    /** The token must not get into a log. */
    override fun toString() = "Session(${courier.id}@$baseUrl)"
}

interface SessionStore {
    fun load(): Session?
    fun save(session: Session)
    fun clear()
}
