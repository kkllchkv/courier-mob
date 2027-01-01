package com.kkllchkv.courier.api

import com.kkllchkv.courier.outbox.PendingAction
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

@Serializable
data class Courier(val id: String, val name: String)

@Serializable
class LoginResult(@SerialName("access_token") val accessToken: String, val courier: Courier)

class HttpRequest(
    val method: String,
    val url: String,
    val headers: Map<String, String>,
    val body: ByteArray? = null,
)

class HttpResponse(val status: Int, val body: ByteArray)

/** Sends one request. Throws [ApiError] when there is no answer. */
fun interface Transport {
    suspend fun send(request: HttpRequest): HttpResponse
}

/** Calls the backend. The contract is docs/openapi.yaml. */
class ApiClient(baseUrl: String, private val transport: Transport) {
    val baseUrl = baseUrl.trimEnd('/')

    suspend fun login(login: String, password: String): LoginResult =
        decode(send("POST", "v1/auth/login", body = json.encodeToString(LoginBody(login, password))))

    suspend fun logout(token: String) {
        send("POST", "v1/auth/logout", token)
    }

    suspend fun orders(token: String): List<Order> =
        decode<OrdersBody>(send("GET", "v1/orders", token)).orders

    suspend fun order(id: String, token: String): Order = decode(send("GET", "v1/orders/$id", token))

    /** Repeating it with the same key is safe: the server does the change once. */
    suspend fun changeStatus(action: PendingAction, token: String): Order = decode(
        send(
            "POST", "v1/orders/${action.orderId}/status", token,
            body = json.encodeToString(StatusBody(action.status, action.version, action.reason)),
            headers = mapOf("Idempotency-Key" to action.id),
        ),
    )

    suspend fun uploadPhoto(jpeg: ByteArray, orderId: String, token: String): Order =
        decode(exchange("PUT", "v1/orders/$orderId/photo", token, jpeg, mapOf("Content-Type" to "image/jpeg")))

    private suspend fun send(
        method: String,
        path: String,
        token: String? = null,
        body: String? = null,
        headers: Map<String, String> = emptyMap(),
    ): String {
        val type = if (body != null) mapOf("Content-Type" to "application/json") else emptyMap()
        return exchange(method, path, token, body?.encodeToByteArray(), type + headers)
    }

    private suspend fun exchange(
        method: String,
        path: String,
        token: String?,
        body: ByteArray?,
        headers: Map<String, String>,
    ): String {
        val auth = if (token != null) mapOf("Authorization" to "Bearer $token") else emptyMap()
        val response = transport.send(HttpRequest(method, "$baseUrl/$path", auth + headers, body))
        val text = response.body.decodeToString()
        if (response.status in 200..299) return text
        val error = try {
            json.decodeFromString<ErrorBody>(text)
        } catch (_: IllegalArgumentException) {
            null
        }
        if (error?.error?.code == "version_conflict" && error.order != null) throw ApiError.Conflict(error.order)
        throw ApiError.Server(response.status, error?.error?.code)
    }

    private inline fun <reified T> decode(text: String): T = try {
        json.decodeFromString<T>(text)
    } catch (_: SerializationException) {
        throw ApiError.BadResponse
    } catch (_: IllegalArgumentException) {
        throw ApiError.BadResponse
    }

    @Serializable
    private class LoginBody(val login: String, val password: String)

    @Serializable
    private class OrdersBody(val orders: List<Order>)

    @Serializable
    private class StatusBody(val status: OrderStatus, val version: Int, val reason: String?)

    @Serializable
    private class ErrorBody(val error: Detail, val order: Order? = null) {
        @Serializable
        class Detail(val code: String)
    }

    companion object {
        @OptIn(ExperimentalSerializationApi::class)
        val json = Json {
            ignoreUnknownKeys = true
            explicitNulls = false
        }
    }
}
