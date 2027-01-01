import Foundation
import Observation
import UserNotifications

/// Notifications from the dispatcher. The payload is described in docs/stage-6-ios.md.
/// There is no device token: real delivery needs a paid Apple account, so they come from `simctl push`.
@MainActor
@Observable
final class PushModel: NSObject {
    enum State { case unknown, notAsked, allowed, denied }

    private(set) var state = State.unknown
    private let router: Router

    /// Must be created before the app finishes launching: otherwise the tap that started it is lost.
    init(router: Router) {
        self.router = router
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func refresh() async {
        state = switch await Self.status() {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed
        }
    }

    func requestAccess() async {
        await Self.request()
        await refresh()
    }

    /// Order numbers of one courier must not stay on the screen for the next one.
    func clearDelivered() { UNUserNotificationCenter.current().removeAllDeliveredNotifications() }

    nonisolated private static func status() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings {
                continuation.resume(returning: $0.authorizationStatus)
            }
        }
    }

    nonisolated private static func request() async {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                continuation.resume()
            }
        }
    }
}

extension PushModel: UNUserNotificationCenterDelegate {
    /// The app is open: show the banner anyway and load what has changed.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in router.reload() }
        completionHandler([.banner, .list, .sound])
    }

    /// A tap, also the one that started the app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let link = response.notification.request.content.userInfo["link"] as? String
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let url = link.flatMap(URL.init(string:)) {
            Task { @MainActor in router.open(url) }
        }
        completionHandler()
    }
}
