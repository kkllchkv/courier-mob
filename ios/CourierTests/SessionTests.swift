import Foundation
import Testing
@testable import Courier

@MainActor
struct SessionTests {
    @Test func loginSavesTheSession() async throws {
        let store = MemoryStore()
        let body = #"{"access_token":"t-1","expires_at":"2027-01-01T12:00:00Z","courier":{"id":"c-1","name":"Анна Тестова"}}"#
        let model = SessionModel(api: client(200, body), store: store)
        try await model.logIn("anna", password: "x")
        #expect(model.session == anna)
        #expect(SessionModel(api: client(200, ""), store: store).session == anna)
    }

    @Test func failedLoginSavesNothing() async {
        let store = MemoryStore()
        let model = SessionModel(api: client(401, errorBody("invalid_credentials")), store: store)
        await #expect(throws: APIError.self) { try await model.logIn("anna", password: "no") }
        #expect(model.session == nil && store.saved == nil)
    }

    @Test(arguments: ["token_expired", "unauthorized"])
    func deadTokenReturnsToLogin(code: String) async {
        let store = MemoryStore(anna)
        let model = SessionModel(api: client(401, errorBody(code)), store: store)
        await #expect(throws: APIError.self) { try await model.orders() }
        #expect(model.session == nil && store.saved == nil)
        #expect(model.notice == APIError.server(status: 401, code: code).message)
    }

    @Test func serverErrorKeepsTheSession() async {
        let store = MemoryStore(anna)
        let model = SessionModel(api: client(503, errorBody("injected_fault")), store: store)
        await #expect(throws: APIError.self) { try await model.orders() }
        #expect(model.session == anna && store.saved == anna)
    }

    @Test func logoutClearsTheTokenWithoutConnection() async {
        let store = MemoryStore(anna)
        let model = SessionModel(api: client(failing: .notConnectedToInternet), store: store)
        await model.logOut()
        #expect(model.session == nil && store.saved == nil && model.notice == nil)
    }

    @Test func sessionOfAnotherServerIsDropped() {
        let store = MemoryStore(anna)
        let other = APIClient(baseURL: URL(string: "http://192.168.1.10:8080")!)
        #expect(SessionModel(api: other, store: store).session == nil)
        #expect(store.saved == nil)
    }

    @Test func keychainKeepsTheSession() throws {
        let store = KeychainSessionStore(service: "courier.tests")
        defer { try? store.clear() }
        try store.save(anna)
        #expect(try store.load() == anna)
        try store.clear()
        #expect(try store.load() == nil)
    }

    @Test func failedRefreshKeepsTheList() async {
        var answers: [Result<Int, APIError>] = [.success(1), .failure(.timeout), .success(2)]
        let loader = Loader { try answers.removeFirst().get() }
        await loader.load()
        await loader.load()
        #expect(loader.value == 1 && loader.error == .timeout)
        await loader.load()
        #expect(loader.value == 2 && loader.error == nil)
    }
}
