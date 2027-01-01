import SwiftUI

/// Asks for notifications when the courier wants them, not at the first launch. Empty once they are allowed.
struct PushSection: View {
    let push: PushModel

    @Environment(\.openURL) private var openURL

    private typealias ID = AccessibilityID.Orders

    var body: some View {
        switch push.state {
        case .unknown, .allowed:
            EmptyView()
        case .notAsked:
            Section {
                Button("Включить уведомления", systemImage: "bell") { Task { await push.requestAccess() } }
                    .accessibilityIdentifier(ID.pushAllow)
            } footer: {
                Text("Сообщим о новом заказе и об отмене.")
            }
        case .denied:
            Section {
                Text("Уведомления выключены. О новых заказах и отменах вы узнаете, только когда откроете приложение")
                    .accessibilityIdentifier(ID.pushDenied)
                Button("Открыть Настройки") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier(ID.pushSettings)
            }
        }
    }
}
