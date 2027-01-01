import SwiftUI

struct HomeView: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Курьер")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(AccessibilityID.Home.title)
            Text("Заказы появятся на следующем этапе")
                .multilineTextAlignment(.center)
                .accessibilityIdentifier(AccessibilityID.Home.message)
            Text("Версия \(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(AccessibilityID.Home.version)
        }
        .padding()
    }
}

private extension Bundle {
    var shortVersion: String { string("CFBundleShortVersionString") }
    var buildNumber: String { string("CFBundleVersion") }

    func string(_ key: String) -> String {
        object(forInfoDictionaryKey: key) as? String ?? "?"
    }
}

#Preview {
    HomeView()
}
