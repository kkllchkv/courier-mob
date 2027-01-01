import SwiftUI

/// How far the customer is, or why that is not known.
struct DistanceRows: View {
    let order: Order
    let location: LocationModel

    @Environment(\.openURL) private var openURL

    private typealias ID = AccessibilityID.Order

    var body: some View {
        switch location.state {
        case .notAsked:
            Button("Показать расстояние", systemImage: "location") { location.requestAccess() }
                .accessibilityIdentifier(ID.distanceAllow)
        case .denied:
            Text("Нет доступа к геопозиции. Разрешите его в Настройках, чтобы видеть расстояние до клиента")
                .accessibilityIdentifier(ID.distanceDenied)
            Button("Открыть Настройки") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .accessibilityIdentifier(ID.distanceSettings)
        case .searching:
            ProgressView("Определяем расстояние…")
                .accessibilityIdentifier(ID.distanceLoading)
        case .failed:
            Text("Не удалось определить, где вы. Попробуем ещё раз сами")
                .accessibilityIdentifier(ID.distanceError)
        case .found(let position):
            Field("Расстояние", Distance.text(from: position, to: order), ID.distance)
            if !position.isPrecise {
                Text("Точная геопозиция выключена, поэтому расстояние примерное")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(ID.distanceApproximate)
            }
        }
    }
}
