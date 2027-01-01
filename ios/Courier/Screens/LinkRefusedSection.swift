import SwiftUI

/// A part of the screen, not an alert: an alert is lost when the link starts the app or a sheet is open.
struct LinkRefusedSection: View {
    let router: Router

    private typealias ID = AccessibilityID.Link

    var body: some View {
        if router.isLinkRefused {
            Section {
                Label("Ссылка не подходит. Приложение не знает, что по ней открыть", systemImage: "exclamationmark.triangle")
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(ID.refused)
                Button("Понятно") { router.isLinkRefused = false }
                    .accessibilityIdentifier(ID.dismiss)
            }
        }
    }
}
