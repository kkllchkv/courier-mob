import Network
import SwiftUI

@main
struct CourierApp: App {
    @State private var session: SessionModel
    @State private var outbox: Outbox
    @State private var router: Router
    @State private var push: PushModel
    @State private var location = LocationModel()
    @State private var wasInBackground = false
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
        let router = Router(session: session)
        _router = State(initialValue: router)
        _push = State(initialValue: PushModel(router: router))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let current = session.session {
                    // A new id per session, so one courier never sees another's screens.
                    OrdersView(session: session, outbox: outbox, router: router, push: push, location: location)
                        .id(current.token)
                } else {
                    LoginView(session: session, router: router)
                }
            }
            .onOpenURL { router.open($0) }
            .onChange(of: session.session?.courier.id, initial: true) { _, id in
                if let id { router.signedIn(id) }
            }
            .alert("Ссылка не подходит", isPresented: $router.isLinkRefused) {
                Button("Понятно") {}.accessibilityIdentifier(AccessibilityID.Link.dismiss)
            } message: {
                Text("Приложение не знает, что по ней открыть.")
            }
            .task {
                for await path in NWPathMonitor() where path.status == .satisfied { outbox.sync() }
            }
        }
        .onChange(of: phase) {
            if phase == .background { wasInBackground = true }
            guard phase == .active else { return }
            outbox.sync()
            Task { await push.refresh() }
            // A notification may have come meanwhile, and the courier opened the app by its icon.
            if wasInBackground {
                wasInBackground = false
                router.reload()
            }
        }
    }
}
