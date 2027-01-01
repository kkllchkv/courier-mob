import SwiftUI

struct OrderView: View {
    private let outbox: Outbox
    private let router: Router
    private let location: LocationModel
    @State private var loader: Loader<Order>

    private typealias ID = AccessibilityID.Order

    init(outbox: Outbox, router: Router, location: LocationModel, id: String) {
        self.outbox = outbox
        self.router = router
        self.location = location
        _loader = State(initialValue: Loader { try await outbox.order(id) })
    }

    var body: some View {
        List {
            LinkRefusedSection(router: router)
            if let error = loader.error {
                ErrorRow(error: error, messageID: ID.error, retryID: ID.retry, loader: loader)
            }
            if let order = loader.value.map({ outbox.current($0) }) {
                OrderActions(order: order, outbox: outbox)
                details(order)
            } else if loader.error == nil {
                ProgressView("Загружаем заказ…")
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier(ID.loading)
            }
        }
        .accessibilityIdentifier(ID.list)
        .refreshable { await Task { await loader.load() }.value }
        .navigationTitle(loader.value?.number ?? "Заказ")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loader.load() }
        .onChange(of: outbox.revision) { Task { await loader.load() } }
        .onChange(of: router.reloads) { Task { await loader.load() } }
        .task(id: needsLocation) { if needsLocation { await location.watch() } }
    }

    /// The way to a closed order is of no use, so the position is not asked for.
    private var needsLocation: Bool {
        guard let order = loader.value.map({ outbox.current($0) }) else { return false }
        return order.hasCoordinates && !order.status.isFinal
    }

    @ViewBuilder
    private func details(_ order: Order) -> some View {
        Section {
            Field("Номер", order.number, ID.number)
            Field("Статус", order.status.title, ID.status, symbol: order.status.symbol)
            if let reason = order.failureReason {
                Field("Причина", reason, ID.failureReason)
            }
            Field("Фото", order.hasPhoto ? "Есть" : "Нет", ID.photo)
        }
        Section("Доставка") {
            Field("Клиент", order.customer, ID.customer)
            Field("Телефон", order.phone, ID.phone)
            Field("Адрес", order.address, ID.address)
            Field("Координаты", "\(order.lat), \(order.lon)", ID.coordinates)
            if needsLocation { DistanceRows(order: order, location: location) }
            Field("Комментарий", order.comment.isEmpty ? "Нет" : order.comment, ID.comment)
        }
        Section("Служебное") {
            Field("ID", order.id, ID.id)
            Field("Версия", String(order.version), ID.version)
            Field("Создан", order.createdAt.formatted(Self.dateStyle), ID.createdAt)
            Field("Изменён", order.updatedAt.formatted(Self.dateStyle), ID.updatedAt)
        }
    }

    private static let dateStyle = Date.FormatStyle(date: .numeric, time: .standard)
}

/// A caption with a value. Tests read the caption from the label and the text from the value.
struct Field: View {
    let title: String
    let text: String
    let id: String
    let symbol: String?

    init(_ title: String, _ text: String, _ id: String, symbol: String? = nil) {
        self.title = title
        self.text = text
        self.id = id
        self.symbol = symbol
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(text)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(title)
        .accessibilityValue(text)
        .accessibilityIdentifier(id)
    }
}
