import Foundation
import Observation

/// Which order is open. Lives longer than the screens, so a link opened before the login
/// and the order open when the session expired are still there after it.
@MainActor
@Observable
final class Router {
    /// Ids of the open orders, at most one.
    var path: [String] = []
    var isLinkRefused = false
    /// Grows when the screens should load fresh data.
    private(set) var reloads = 0

    /// Whose order is open. Nil for a link opened before the login: it waits for any courier.
    private var owner: String?
    private let session: SessionModel

    init(session: SessionModel) {
        self.session = session
    }

    func open(_ url: URL) {
        guard let link = Link(url) else {
            isLinkRefused = true
            return
        }
        isLinkRefused = false
        switch link {
        case .orders: path = []
        case .order(let id): path = [id]
        }
        owner = session.session?.courier.id
        reload()
    }

    func reload() { reloads += 1 }

    /// Another courier must not land on the order of the previous one.
    func signedIn(_ courierID: String) {
        if let owner, owner != courierID { path = [] }
        owner = courierID
    }

    func signedOut() {
        path = []
        owner = nil
    }
}
