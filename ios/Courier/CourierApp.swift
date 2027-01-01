import SwiftUI

@main
struct CourierApp: App {
    @State private var session: SessionModel

    init() {
        let config = AppConfig.current()
        // The Keychain outlives the app: a fresh install must not open someone's old session.
        let isFirstLaunch = !UserDefaults.standard.bool(forKey: "launchedBefore")
        UserDefaults.standard.set(true, forKey: "launchedBefore")
        _session = State(initialValue: SessionModel(
            api: APIClient(baseURL: config.baseURL),
            store: KeychainSessionStore(),
            reset: config.resetSession || isFirstLaunch
        ))
    }

    var body: some Scene {
        WindowGroup {
            if let current = session.session {
                // A new id per session, so one courier never sees another's screens.
                OrdersView(session: session).id(current.token)
            } else {
                LoginView(session: session)
            }
        }
    }
}
