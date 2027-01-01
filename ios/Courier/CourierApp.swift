import Network
import SwiftUI

@main
struct CourierApp: App {
    @State private var session: SessionModel
    @State private var outbox: Outbox
    @Environment(\.scenePhase) private var phase

    init() {
        let config = AppConfig.current()
        // The Keychain outlives the app: a fresh install must not open someone's old session.
        let isFirstLaunch = !UserDefaults.standard.bool(forKey: "launchedBefore")
        UserDefaults.standard.set(true, forKey: "launchedBefore")
        let session = SessionModel(
            api: APIClient(baseURL: config.baseURL),
            store: KeychainSessionStore(),
            reset: config.resetSession || isFirstLaunch
        )
        _session = State(initialValue: session)
        _outbox = State(initialValue: Outbox(session: session, store: .standard))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let current = session.session {
                    // A new id per session, so one courier never sees another's screens.
                    OrdersView(session: session, outbox: outbox).id(current.token)
                } else {
                    LoginView(session: session)
                }
            }
            .task {
                for await path in NWPathMonitor() where path.status == .satisfied { outbox.sync() }
            }
        }
        .onChange(of: phase) {
            if phase == .active { outbox.sync() }
        }
    }
}
