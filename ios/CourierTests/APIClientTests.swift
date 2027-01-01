import Foundation
import Testing
@testable import Courier

struct APIClientTests {
    @Test func decodesOrders() async throws {
        let orders = try await client(200, #"{"orders":[\#(orderBody(status: "picked_up"))]}"#).orders(token: "t")
        let order = try #require(orders.first)
        #expect(order.status == .pickedUp)
        #expect(order.customer == "Мария")
        #expect(order.failureReason == nil)
        #expect(!order.hasPhoto)
    }

    @Test func unknownStatusDoesNotBreakTheOrder() async throws {
        let order = try await client(200, orderBody(status: "teleported")).order("o-1", token: "t")
        #expect(order.status == .unknown)
    }

    @Test(arguments: [
        ("2027-01-01T00:00:00Z", 0.0), ("2027-01-01T00:00:00.5Z", 0.5), ("2027-01-01T00:00:00.233059Z", 0.233059),
    ])
    func readsDatesWithAnyFraction(text: String, fraction: Double) throws {
        let date = try #require(APIClient.serverDate(text))
        #expect(abs(date.timeIntervalSince1970 - 1_798_761_600 - fraction) < 0.000_01)
    }

    @Test func sendsTokenAndPath() async throws {
        let client = APIClient(baseURL: server) { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:8080/v1/orders/o-1")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t")
            return (Data(orderBody().utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        _ = try await client.order("o-1", token: "t")
    }

    @Test(arguments: [
        (401, "invalid_credentials", "Неверный логин или пароль", false),
        (401, "token_expired", "Сессия истекла. Войдите снова", true),
        (401, "unauthorized", "Сессия завершена. Войдите снова", true),
        (404, "order_not_found", "Заказ не найден", false),
        (503, "injected_fault", "Ошибка на сервере. Попробуйте ещё раз", false),
        (401, "injected_fault", "Сервер отклонил запрос", false),
    ])
    func mapsServerErrors(status: Int, code: String, message: String, endsSession: Bool) async {
        let error = await #expect(throws: APIError.self) {
            try await client(status, errorBody(code)).orders(token: "t")
        }
        #expect(error == .server(status: status, code: code))
        #expect(error?.message == message)
        #expect(error?.endsSession == endsSession)
    }

    @Test(arguments: [
        (URLError.Code.timedOut, APIError.timeout), (.notConnectedToInternet, .offline), (.cannotConnectToHost, .unreachable),
    ])
    func mapsNetworkErrors(code: URLError.Code, expected: APIError) async {
        await #expect(throws: expected) { try await client(failing: code).orders(token: "t") }
    }

    @Test func plainTextErrorAndBrokenBody() async {
        await #expect(throws: APIError.server(status: 502, code: nil)) {
            try await client(502, "Bad Gateway").orders(token: "t")
        }
        await #expect(throws: APIError.badResponse) { try await client(200, "{}").orders(token: "t") }
    }
}
