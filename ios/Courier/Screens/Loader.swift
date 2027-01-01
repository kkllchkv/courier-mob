import Observation

/// Loads a value and keeps the last good one when a refresh fails.
@MainActor
@Observable
final class Loader<Value: Sendable> {
    private(set) var value: Value?
    private(set) var error: APIError?
    private(set) var isLoading = false

    private let fetch: () async throws -> Value

    init(fetch: @escaping () async throws -> Value) {
        self.fetch = fetch
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            value = try await fetch()
            error = nil
        } catch let failure as APIError {
            error = failure
        } catch {
            // Cancelled: the screen is gone or is loading again.
        }
    }
}
