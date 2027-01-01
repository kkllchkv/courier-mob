import SwiftUI

struct OrdersView: View {
    let session: SessionModel
    @State private var loader: Loader<[Order]>

    private typealias ID = AccessibilityID.Orders

    init(session: SessionModel) {
        self.session = session
        _loader = State(initialValue: Loader { try await session.orders() })
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = loader.error {
                    ErrorRow(error: error, messageID: ID.error, retryID: ID.retry, loader: loader)
                }
                if let orders = loader.value {
                    if orders.isEmpty {
                        Text("Заказов пока нет")
                            .accessibilityIdentifier(ID.empty)
                    }
                    ForEach(orders) { order in
                        NavigationLink(value: order.id) { OrderRow(order: order) }
                            .accessibilityIdentifier(ID.row(order.id))
                    }
                } else if loader.error == nil {
                    ProgressView("Загружаем заказы…")
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier(ID.loading)
                }
            }
            .accessibilityIdentifier(ID.list)
            // A task of its own: SwiftUI cancels the refresh when the list redraws.
            .refreshable { await Task { await loader.load() }.value }
            .navigationTitle("Заказы")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { OrderView(session: session, id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Выйти") { Task { await session.logOut() } }
                        .accessibilityIdentifier(ID.logout)
                }
            }
            .onAppear { Task { await loader.load() } }
        }
    }
}

private struct OrderRow: View {
    let order: Order
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(order.number).font(.headline)
            Text(order.address)
            Group {
                // With very large text the icon leaves too little room for the word.
                if textSize.isAccessibilitySize {
                    Text(order.status.title)
                } else {
                    Label(order.status.title, systemImage: order.status.symbol)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}

struct ErrorRow<Value: Sendable>: View {
    let error: APIError
    let messageID: String
    let retryID: String
    let loader: Loader<Value>

    var body: some View {
        Section {
            Label(error.message, systemImage: "exclamationmark.triangle")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(messageID)
            Button("Повторить") { Task { await loader.load() } }
                .disabled(loader.isLoading)
                .accessibilityIdentifier(retryID)
        }
    }
}
