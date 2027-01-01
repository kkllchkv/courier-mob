import Foundation

struct Courier: Codable, Equatable, Sendable {
    let id: String
    let name: String
}

struct LoginResult: Decodable, Sendable {
    let accessToken: String
    let courier: Courier
}

/// Calls the backend. The contract is docs/openapi.yaml.
struct APIClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    let baseURL: URL
    var transport: Transport = Self.network

    func login(_ login: String, password: String) async throws -> LoginResult {
        var request = request("POST", "v1/auth/login")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["login": login, "password": password])
        return try decode(try await send(request))
    }

    func logout(token: String) async throws {
        _ = try await send(request("POST", "v1/auth/logout", token: token))
    }

    func orders(token: String) async throws -> [Order] {
        struct Body: Decodable { let orders: [Order] }
        let body: Body = try decode(try await send(request("GET", "v1/orders", token: token)))
        return body.orders
    }

    func order(_ id: String, token: String) async throws -> Order {
        try decode(try await send(request("GET", "v1/orders/\(id)", token: token)))
    }

    /// Repeating it with the same key is safe: the server does the change once.
    func changeStatus(_ action: PendingAction, token: String) async throws -> Order {
        struct Body: Encodable {
            let status: OrderStatus
            let version: Int
            let reason: String?
        }
        var request = request("POST", "v1/orders/\(action.orderID)/status", token: token)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(action.id, forHTTPHeaderField: "Idempotency-Key")
        // Sorted, so that a retry has the same body.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try encoder.encode(
            Body(status: action.status, version: action.version, reason: action.reason))
        return try decode(try await send(request))
    }

    func uploadPhoto(_ jpeg: Data, for orderID: String, token: String) async throws -> Order {
        var request = request("PUT", "v1/orders/\(orderID)/photo", token: token)
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.httpBody = jpeg
        return try decode(try await send(request))
    }

    private func request(_ method: String, _ path: String, token: String? = nil) -> URLRequest {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.httpMethod = method
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport(request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw APIError(error)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let body = try? Self.decoder.decode(ErrorBody.self, from: data)
            if body?.error.code == "version_conflict", let order = body?.order { throw APIError.conflict(order) }
            throw APIError.server(status: http.statusCode, code: body?.error.code)
        }
        return data
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.badResponse
        }
    }

    private struct ErrorBody: Decodable {
        struct Detail: Decodable { let code: String }
        let error: Detail
        let order: Order?
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = serverDate(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "bad date \(text)")
            }
            return date
        }
        return decoder
    }

    /// RFC 3339 with any number of fraction digits: Go drops trailing zeros.
    static func serverDate(_ text: String) -> Date? {
        let fraction = text.firstMatch(of: /\.[0-9]+/)
        let whole = text.replacing(/\.[0-9]+/, with: "")
        guard let date = try? Date(whole, strategy: .iso8601) else { return nil }
        return date.addingTimeInterval(fraction.flatMap { Double("0\($0.output)") } ?? 0)
    }

    /// No disk cache: answers hold customers' personal data.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    private static let network: Transport = { try await session.data(for: $0) }
}
