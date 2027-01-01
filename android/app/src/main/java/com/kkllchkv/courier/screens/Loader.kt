package com.kkllchkv.courier.screens

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.session.SignedOutException

/** Loads a value and keeps the last good one when a refresh fails. */
class Loader<T : Any>(private val fetch: suspend () -> T) {
    var value: T? by mutableStateOf(null)
        private set
    var error: ApiError? by mutableStateOf(null)
        private set
    var isLoading by mutableStateOf(false)
        private set

    suspend fun load() {
        if (isLoading) return
        isLoading = true
        try {
            value = fetch()
            error = null
        } catch (e: ApiError) {
            error = e
        } catch (_: SignedOutException) {
            // The screen is about to close.
        } finally {
            isLoading = false
        }
    }
}
