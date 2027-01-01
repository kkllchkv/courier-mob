import SwiftUI

struct OrdersView: View {
    let session: SessionModel
    let outbox: Outbox
    @State private var isLeaving = false
    @State private var loader: Loader<[Order]>

    private typealias ID = AccessibilityID.Orders

    init(session: SessionModel, outbox: Outbox) {
        self.session = session
        self.outbox = outbox
        _loader = State(initialValue: Loader { try await outbox.orders() })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ErrorBanner(messageID: ID.error, retryID: ID.retry, loader: loader)
                List {
                    ForEach(outbox.rejections) {
                        RejectionSection(rejection: $0, outbox: outbox, showsNumber: true)
                    }
                    if !outbox.actions.isEmpty { QueueSection(outbox: outbox) }
                    if let orders = loader.value?.map({ outbox.current($0) }) {
                        if orders.isEmpty {
                            Text("Заказов пока нет")
                                .accessibilityIdentifier(ID.empty)
                        }
                        ForEach(orders) { order in
                            NavigationLink(value: order.id) { OrderRow(order: order, isPending: outbox.hasActions(for: order.id)) }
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
            }
            .navigationTitle("Заказы")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { OrderView(outbox: outbox, id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Выйти") {
                        if outbox.actions.isEmpty { logOut() } else { isLeaving = true }
                    }
                    .accessibilityIdentifier(ID.logout)
                }
            }
            .alert("Есть неотправленные действия", isPresented: $isLeaving) {
                Button("Выйти", role: .destructive, action: logOut)
                    .accessibilityIdentifier(ID.logoutConfirm)
                Button("Остаться", role: .cancel) {}
            } message: {
                Text("Они останутся на телефоне и отправятся, когда вы снова войдёте.")
            }
            .onAppear { Task { await loader.load() } }
        }
        .onChange(of: outbox.revision) { Task { await loader.load() } }
        .task { outbox.sync() }
    }

    private func logOut() {
        Task { await session.logOut() }
    }
}

private struct QueueSection: View {
    let outbox: Outbox

    private typealias ID = AccessibilityID.Orders

    var body: some View {
        Section {
            Label("Ждут отправки: \(outbox.actions.count)", systemImage: "arrow.triangle.2.circlepath")
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(ID.queue)
            Button(outbox.isSending ? "Отправляем…" : "Отправить сейчас") { outbox.sync() }
                .disabled(outbox.isSending)
                .accessibilityIdentifier(ID.queueSend)
        } footer: {
            if let error = outbox.lastError { Text(error.message) }
        }
    }
}

private struct OrderRow: View {
    let order: Order
    let isPending: Bool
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
            if isPending { Text("Ждёт отправки").font(.subheadline) }
        }
    }
}

/// Stays above the list. As a row of the list it ended up out of sight after a failed refresh.
struct ErrorBanner<Value: Sendable>: View {
    let messageID: String
    let retryID: String
    let loader: Loader<Value>

    var body: some View {
        if let error = loader.error {
            VStack(alignment: .leading) {
                Label(error.message, systemImage: "exclamationmark.triangle")
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(messageID)
                Button("Повторить") { Task { await loader.load() } }
                    .buttonStyle(.bordered)
                    .disabled(loader.isLoading)
                    .accessibilityIdentifier(retryID)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.bar)
        }
    }
}
