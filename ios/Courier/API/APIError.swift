import Foundation

enum APIError: Error, Equatable {
    /// The server answered with an error. `code` is `error.code` from the contract.
    case server(status: Int, code: String?)
    /// The order has changed on the server. Here is how it looks now.
    case conflict(Order)
    case timeout
    case offline
    case unreachable
    case badResponse

    init(_ error: URLError) {
        switch error.code {
        case .timedOut: self = .timeout
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: self = .offline
        default: self = .unreachable
        }
    }

    /// The token no longer works, so the courier has to sign in again.
    var endsSession: Bool {
        guard case .server(_, let code) = self else { return false }
        return code == "token_expired" || code == "unauthorized"
    }

    /// The same request may work later. An answer without a code did not come from our backend.
    var isTemporary: Bool {
        switch self {
        case .server(let status, let code): status >= 500 || status == 408 || status == 429 || code == nil
        case .conflict: false
        case .timeout, .offline, .unreachable, .badResponse: true
        }
    }

    var message: String {
        switch self {
        case .server(_, "invalid_credentials"): "Неверный логин или пароль"
        case .server(_, "token_expired"): "Сессия истекла. Войдите снова"
        case .server(_, "unauthorized"): "Сессия завершена. Войдите снова"
        case .server(_, "order_not_found"): "Заказ не найден"
        case .server(_, "photo_required"): "Серверу не хватает фото доставки"
        case .server(_, "photo_not_allowed"): "К этому заказу сейчас нельзя приложить фото"
        case .server(_, "photo_too_large"): "Фото слишком большое"
        case .server(_, "unsupported_photo"): "Сервер не принял формат фото"
        case .conflict: "Заказ изменился на сервере. Проверьте его и решите заново"
        case .server(500..., _): "Ошибка на сервере. Попробуйте ещё раз"
        case .server: "Сервер отклонил запрос"
        case .timeout: "Сервер не ответил вовремя. Попробуйте ещё раз"
        case .offline: "Нет связи. Проверьте интернет и попробуйте ещё раз"
        case .unreachable: "Не удалось подключиться к серверу"
        case .badResponse: "Сервер прислал непонятный ответ"
        }
    }
}
