import Foundation
import Observation
import os

/// Who is signed in. Screens get data only through it, so an expired token ends the session everywhere.
@MainActor
@Observable
final class SessionModel {
    private(set) var session: Session?
    /// Why the courier was signed out, shown on the login screen.
    private(set) var notice: String?

    let api: APIClient
    private let store: SessionStore
    private let log = Logger(subsystem: "com.kkllchkv.courier", category: "session")

    init(api: APIClient, store: SessionStore, reset: Bool = false) {
        self.api = api
        self.store = store
        if reset { clearStore() }
        do {
            session = try store.load()
        } catch {
            log.error("cannot read the saved session: \(error)")
        }
        if let session, session.baseURL != api.baseURL {
            self.session = nil
            clearStore()
        }
    }

    func logIn(_ login: String, password: String) async throws {
        let result = try await api.login(login, password: password)
        let session = Session(token: result.accessToken, courier: result.courier, baseURL: api.baseURL)
        do {
            try store.save(session)
        } catch {
            // The courier can still work, but will have to sign in after a restart.
            log.error("cannot save the session: \(error)")
        }
        notice = nil
        self.session = session
    }

    /// Clears the token first: signing out must work without a connection.
    func logOut() async {
        guard let token = session?.token else { return }
        session = nil
        notice = nil
        clearStore()
        try? await api.logout(token: token)
    }

    func orders() async throws -> [Order] {
        try await authorized { try await $0.orders(token: $1) }
    }

    func order(_ id: String) async throws -> Order {
        try await authorized { try await $0.order(id, token: $1) }
    }

    func changeStatus(_ action: PendingAction) async throws -> Order {
        try await authorized { try await $0.changeStatus(action, token: $1) }
    }

    func uploadPhoto(_ jpeg: Data, for orderID: String) async throws -> Order {
        try await authorized { try await $0.uploadPhoto(jpeg, for: orderID, token: $1) }
    }

    private func authorized<T: Sendable>(
        _ call: @Sendable (APIClient, String) async throws -> T
    ) async throws -> T {
        guard let token = session?.token else { throw CancellationError() }
        do {
            return try await call(api, token)
        } catch let error as APIError where error.endsSession {
            // A late answer to an old token must not end a newer session.
            if session?.token == token {
                session = nil
                notice = error.message
                clearStore()
            }
            throw error
        }
    }

    private func clearStore() {
        do {
            try store.clear()
        } catch {
            log.error("cannot clear the session: \(error)")
        }
    }
}
