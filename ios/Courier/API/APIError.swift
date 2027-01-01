import Foundation

enum APIError: Error, Equatable {
    /// The server answered with an error. `code` is `error.code` from the contract.
    case server(status: Int, code: String?)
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

    var message: String {
        switch self {
        case .server(_, "invalid_credentials"): "Неверный логин или пароль"
        case .server(_, "token_expired"): "Сессия истекла. Войдите снова"
        case .server(_, "unauthorized"): "Сессия завершена. Войдите снова"
        case .server(_, "order_not_found"): "Заказ не найден"
        case .server(500..., _): "Ошибка на сервере. Попробуйте ещё раз"
        case .server: "Сервер отклонил запрос"
        case .timeout: "Сервер не ответил вовремя. Попробуйте ещё раз"
        case .offline: "Нет связи. Проверьте интернет и попробуйте ещё раз"
        case .unreachable: "Не удалось подключиться к серверу"
        case .badResponse: "Сервер прислал непонятный ответ"
        }
    }
}
