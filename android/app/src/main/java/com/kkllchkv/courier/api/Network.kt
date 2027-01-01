package com.kkllchkv.courier.api

import java.io.IOException
import java.net.SocketTimeoutException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import okhttp3.ConnectionPool
import okhttp3.Headers.Companion.toHeaders
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** The real network. No disk cache: answers hold customers' personal data. */
class Network(private val isOnline: () -> Boolean) : Transport {
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        // The server closes an idle connection after 30 seconds, so we stop using it earlier.
        .connectionPool(ConnectionPool(5, 20, TimeUnit.SECONDS))
        .build()

    override suspend fun send(request: HttpRequest): HttpResponse {
        val body = request.body ?: if (request.method == "GET") null else ByteArray(0)
        val call = Request.Builder()
            .url(request.url)
            .headers(request.headers.toHeaders())
            .method(request.method, body?.toRequestBody())
            .build()
        return try {
            runInterruptible(Dispatchers.IO) {
                client.newCall(call).execute().use { HttpResponse(it.code, it.body.bytes()) }
            }
        } catch (_: SocketTimeoutException) {
            throw ApiError.Timeout
        } catch (_: IOException) {
            throw if (isOnline()) ApiError.Unreachable else ApiError.Offline
        }
    }
}
