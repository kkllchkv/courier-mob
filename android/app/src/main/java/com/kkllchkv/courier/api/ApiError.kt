package com.kkllchkv.courier.api

sealed class ApiError : Exception() {
    /** The server answered with an error. [code] is `error.code` from the contract. */
    data class Server(val status: Int, val code: String?) : ApiError()

    /** The order has changed on the server. Here is how it looks now. */
    data class Conflict(val order: Order) : ApiError()

    data object Timeout : ApiError() {
        private fun readResolve(): Any = Timeout
    }

    data object Offline : ApiError() {
        private fun readResolve(): Any = Offline
    }

    data object Unreachable : ApiError() {
        private fun readResolve(): Any = Unreachable
    }

    data object BadResponse : ApiError() {
        private fun readResolve(): Any = BadResponse
    }

    /** The token no longer works, so the courier has to sign in again. */
    val endsSession: Boolean
        get() = this is Server && (code == "token_expired" || code == "unauthorized")

    /** The same request may work later. An answer without a code did not come from our backend. */
    val isTemporary: Boolean
        get() = when (this) {
            is Server -> status >= 500 || status == 408 || status == 429 || code == null
            is Conflict -> false
            Timeout, Offline, Unreachable, BadResponse -> true
        }

    val text: String
        get() = when (this) {
            is Server -> serverText
            is Conflict -> "Заказ изменился на сервере. Проверьте его и решите заново"
            Timeout -> "Сервер не ответил вовремя. Попробуйте ещё раз"
            Offline -> "Нет связи. Проверьте интернет и попробуйте ещё раз"
            Unreachable -> "Не удалось подключиться к серверу"
            BadResponse -> "Сервер прислал непонятный ответ"
        }

    private val Server.serverText: String
        get() = when (code) {
            "invalid_credentials" -> "Неверный логин или пароль"
            "token_expired" -> "Сессия истекла. Войдите снова"
            "unauthorized" -> "Сессия завершена. Войдите снова"
            "order_not_found" -> "Заказ не найден"
            "photo_required" -> "Серверу не хватает фото доставки"
            "photo_not_allowed" -> "К этому заказу сейчас нельзя приложить фото"
            "photo_too_large" -> "Фото слишком большое"
            "unsupported_photo" -> "Сервер не принял формат фото"
            else -> if (status >= 500) "Ошибка на сервере. Попробуйте ещё раз" else "Сервер отклонил запрос"
        }
}
