import Foundation
import Observation
import os

/// The queue of the courier's actions. An action is saved on the phone first and sent after that,
/// so it survives a lost connection, an expired session and a restart.
@MainActor
@Observable
final class Outbox {
    private(set) var state = OutboxState()
    private(set) var isSending = false
    /// Why the last attempt stopped, until the next success.
    private(set) var lastError: APIError?
    /// Grows with every answer about an order: screens reload on it.
    private(set) var revision = 0

    /// Orders from answers to actions, until a list loaded later replaces them.
    private var answers: [String: Order] = [:]
    private var sending: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var failures = 0

    private let session: SessionModel
    private let store: OutboxStore
    private let retryDelay: (Int) -> Duration
    private let log = Logger(subsystem: "com.kkllchkv.courier", category: "outbox")

    init(
        session: SessionModel,
        store: OutboxStore,
        retryDelay: @escaping (Int) -> Duration = { .seconds(min(60, 1 << min($0, 6))) }
    ) {
        self.session = session
        self.store = store
        self.retryDelay = retryDelay
        do {
            state = try store.load()
        } catch {
            log.error("cannot read the queue: \(error)")
        }
    }

    // MARK: What the courier sees

    /// Actions of the signed-in courier only: another one on the same phone must not see them.
    var actions: [PendingAction] { state.actions.filter { $0.owner == owner } }
    var rejections: [Rejection] { state.rejections.filter { $0.owner == owner } }

    func hasActions(for orderID: String) -> Bool { actions.contains { $0.orderID == orderID } }

    func rejection(for orderID: String) -> Rejection? { rejections.first { $0.orderID == orderID } }

    func draft(for orderID: String) -> Data? {
        draftFile(for: orderID).flatMap { try? store.photo($0) }
    }

    func hasDraft(for orderID: String) -> Bool { draftFile(for: orderID) != nil }

    /// The order as it will be once the queue is sent.
    func current(_ loaded: Order) -> Order {
        var order = loaded
        if let answer = answers[order.id], answer.version > order.version { order = answer }
        // An action with an older version is already applied: only its answer got lost.
        for action in actions where action.orderID == order.id && action.version == order.version {
            order.status = action.status
            order.version += 1
            order.failureReason = action.reason
            if action.status == .delivered { order.hasPhoto = true }
        }
        return order
    }

    // MARK: What the courier does

    func perform(_ status: OrderStatus, on loaded: Order, reason: String? = nil) throws {
        let order = current(loaded)
        // The second tap of a double tap finds the status already changed.
        guard let owner, order.status.next.contains(status) else { return }
        let photo = status == .delivered ? draftFile(for: order.id) : nil
        if status == .delivered && photo == nil && !order.hasPhoto { return }
        try commit {
            $0.actions.append(PendingAction(
                id: UUID().uuidString, owner: owner, orderID: order.id, orderNumber: order.number,
                status: status, version: order.version, reason: reason, photo: photo
            ))
            // The photo now belongs to the action. A photo of an order that failed is not needed.
            if status.isFinal { $0.drafts.removeAll { $0.owner == owner && $0.orderID == order.id } }
            $0.rejections.removeAll { $0.owner == owner && $0.orderID == order.id }
        }
        sync()
    }

    func addPhoto(_ data: Data, to orderID: String) throws {
        guard let owner else { return }
        let file = try store.savePhoto(data)
        do {
            try commit {
                $0.drafts.removeAll { $0.owner == owner && $0.orderID == orderID }
                $0.drafts.append(PhotoDraft(owner: owner, orderID: orderID, file: file))
            }
        } catch {
            store.deletePhoto(file)
            throw error
        }
    }

    func dismissRejection(for orderID: String) {
        update { $0.rejections.removeAll { $0.owner == self.owner && $0.orderID == orderID } }
    }

    // MARK: Loading

    func orders() async throws -> [Order] {
        let start = revision
        let orders = try await session.orders()
        loaded(orders, since: start)
        return orders
    }

    func order(_ id: String) async throws -> Order {
        let start = revision
        let order = try await session.order(id)
        loaded([order], since: start)
        return order
    }

    private func loaded(_ orders: [Order], since start: Int) {
        // An answer that came during the load is newer than the loaded orders.
        if start == revision { orders.forEach { answers[$0.id] = nil } }
        let closed = Set(orders.filter(\.status.isFinal).map(\.id))
        if state.drafts.contains(where: { $0.owner == owner && closed.contains($0.orderID) }) {
            update { $0.drafts.removeAll { $0.owner == self.owner && closed.contains($0.orderID) } }
        }
    }

    // MARK: Sending

    /// Sends the queue now. Called after an action, on start, on return to the app and when the network is back.
    func sync() {
        guard !isSending, !actions.isEmpty else { return }
        retry?.cancel()
        isSending = true
        sending = Task { await sendAll() }
    }

    /// For tests: waits until the current attempt ends.
    func finishSending() async { await sending?.value }

    private func sendAll() async {
        defer { isSending = false }
        // An order the server fails on must not hold up the others.
        var skipped: Set<String> = []
        while let action = actions.first(where: { !skipped.contains($0.orderID) }) {
            do {
                let order = try await send(action)
                answers[order.id] = order
                update { $0.actions.removeAll { $0.id == action.id } }
                revision += 1
                failures = 0
                lastError = nil
            } catch let error as APIError {
                if error.endsSession { return }
                if !error.isTemporary {
                    await reject(action, error)
                    continue
                }
                lastError = error
                guard case .server = error else { break }
                skipped.insert(action.orderID)
            } catch is CancellationError {
                // Signed out. The queue waits for this courier to come back.
                return
            } catch {
                log.error("cannot read the photo: \(error)")
                finish(action, order: nil, message: "Фото не сохранилось. Снимите его заново")
            }
        }
        if !actions.isEmpty { scheduleRetry() }
    }

    private func send(_ action: PendingAction) async throws -> Order {
        if let photo = action.photo, !action.photoSent {
            _ = try await session.uploadPhoto(try store.photo(photo), for: action.orderID)
            update { state in
                guard let index = state.actions.firstIndex(where: { $0.id == action.id }) else { return }
                state.actions[index].photoSent = true
            }
        }
        return try await session.changeStatus(action)
    }

    private func reject(_ action: PendingAction, _ error: APIError) async {
        let order: Order?
        if case .conflict(let current) = error { order = current } else { order = try? await session.order(action.orderID) }
        let message = switch order?.status {
        case .cancelled: "Диспетчер отменил заказ. «\(action.status.title)» не отправлено"
        case .some(let status) where status.isFinal: "Заказ уже закрыт: \(status.title). «\(action.status.title)» не отправлено"
        default: "\(error.message). «\(action.status.title)» не отправлено"
        }
        finish(action, order: order, message: message)
    }

    /// Drops a refused action with the later ones for the same order: they were built on it.
    private func finish(_ action: PendingAction, order: Order?, message: String) {
        let dropped = state.actions.filter { $0.owner == action.owner && $0.orderID == action.orderID }
        update { state in
            state.actions.removeAll { dropped.contains($0) }
            state.rejections.removeAll { $0.owner == action.owner && $0.orderID == action.orderID }
            state.rejections.append(Rejection(
                owner: action.owner, orderID: action.orderID, orderNumber: action.orderNumber, message: message
            ))
            // The order is still open, so the courier will need the photo again.
            if order?.status.isFinal != true, let photo = dropped.compactMap(\.photo).last,
               (try? self.store.photo(photo)) != nil {
                state.drafts.append(PhotoDraft(owner: action.owner, orderID: action.orderID, file: photo))
            }
        }
        if let order { answers[order.id] = order }
        revision += 1
    }

    private func scheduleRetry() {
        failures += 1
        let delay = retryDelay(failures)
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { self?.sync() }
        }
    }

    // MARK: Storage

    private var owner: String? {
        session.session.map { "\($0.courier.id)@\($0.baseURL.absoluteString)" }
    }

    private func draftFile(for orderID: String) -> String? {
        state.drafts.first { $0.owner == owner && $0.orderID == orderID }?.file
    }

    /// Saves first: the screen must not show an action that a restart would lose.
    private func commit(_ change: (inout OutboxState) -> Void) throws {
        var new = state
        change(&new)
        try store.save(new)
        let unused = state.photos.subtracting(new.photos)
        state = new
        unused.forEach(store.deletePhoto)
    }

    /// After an answer the queue moves on even if the disk fails: a repeat is safe thanks to the key.
    private func update(_ change: (inout OutboxState) -> Void) {
        do {
            try commit(change)
        } catch {
            log.error("cannot save the queue: \(error)")
            change(&state)
        }
    }
}

private extension OutboxState {
    var photos: Set<String> { Set(actions.compactMap(\.photo) + drafts.map(\.file)) }
}
