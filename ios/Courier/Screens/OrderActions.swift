import SwiftUI

/// What the courier can do with the order now.
struct OrderActions: View {
    let order: Order
    let outbox: Outbox

    @State private var error: String?
    @State private var isPaused = false
    @State private var isFailing = false

    private typealias ID = AccessibilityID.Order

    var body: some View {
        if let rejection = outbox.rejection(for: order.id) {
            RejectionSection(rejection: rejection, outbox: outbox)
        }
        if outbox.hasActions(for: order.id) || error != nil || !order.status.next.isEmpty {
            Section("Действия") {
                if outbox.hasActions(for: order.id) {
                    Label("Ждёт отправки", systemImage: "arrow.triangle.2.circlepath")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(ID.pending)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(ID.actionError)
                }
                buttons.disabled(isPaused)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch order.status {
        case .assigned:
            Button("Принять заказ") { perform(.accepted) }.accessibilityIdentifier(ID.accept)
        case .accepted:
            Button("Забрал заказ") { perform(.pickedUp) }.accessibilityIdentifier(ID.pickUp)
        case .pickedUp:
            PhotoButtons(orderID: order.id, outbox: outbox, error: $error)
            Button("Доставлен") { perform(.delivered) }
                .disabled(!outbox.hasDraft(for: order.id) && !order.hasPhoto)
                .accessibilityIdentifier(ID.deliver)
            Button("Не доставлен", role: .destructive) { isFailing = true }
                .accessibilityIdentifier(ID.fail)
                .sheet(isPresented: $isFailing) {
                    FailureSheet { perform(.failed, reason: $0) }
                }
        case .delivered, .failed, .cancelled, .unknown:
            EmptyView()
        }
    }

    private func perform(_ status: OrderStatus, reason: String? = nil) {
        do {
            try outbox.perform(status, on: order, reason: reason)
            error = nil
        } catch {
            self.error = "Не удалось сохранить действие на телефоне. Проверьте свободное место"
        }
        // The next button takes the same place: a double tap must not press it too.
        isPaused = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            isPaused = false
        }
    }
}

/// Why an action was refused. Shown until the courier confirms.
struct RejectionSection: View {
    let rejection: Rejection
    let outbox: Outbox
    var showsNumber = false

    var body: some View {
        Section {
            Label(
                showsNumber ? "\(rejection.orderNumber). \(rejection.message)" : rejection.message,
                systemImage: "exclamationmark.bubble"
            )
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(AccessibilityID.Rejection.message(rejection.orderID))
            Button("Понятно") { outbox.dismissRejection(for: rejection.orderID) }
                .accessibilityIdentifier(AccessibilityID.Rejection.dismiss(rejection.orderID))
        }
    }
}

private struct FailureSheet: View {
    let submit: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""

    private typealias ID = AccessibilityID.Failure
    private static let suggestions = ["Клиент не отвечает", "Неверный адрес", "Клиент отказался"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Причина") {
                    TextField("Что случилось", text: $reason, axis: .vertical)
                        .accessibilityIdentifier(ID.reason)
                }
                Section("Частые причины") {
                    ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { index, text in
                        Button(text) { reason = text }
                            .accessibilityIdentifier(ID.suggestion(index + 1))
                    }
                }
            }
            .navigationTitle("Не доставлен")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }.accessibilityIdentifier(ID.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Отправить") {
                        submit(trimmed)
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty)
                    .accessibilityIdentifier(ID.submit)
                }
            }
        }
    }

    private var trimmed: String { reason.trimmingCharacters(in: .whitespacesAndNewlines) }
}
