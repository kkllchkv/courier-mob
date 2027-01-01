import Foundation
import Testing
@testable import Courier

/// Answers in order and remembers the requests. The last answer repeats.
private final class Script: @unchecked Sendable {
    enum Answer {
        case reply(Int, String)
        case fail(URLError.Code)
    }

    private let lock = NSLock()
    private var answers: [Answer]
    private var seen: [URLRequest] = []

    init(_ answers: Answer...) { self.answers = answers }

    var requests: [URLRequest] { lock.withLock { seen } }
    /// For example "POST status".
    var calls: [String] { requests.map { "\($0.httpMethod!) \($0.url!.lastPathComponent)" } }

    func then(_ answers: Answer...) { lock.withLock { self.answers = answers } }

    var client: APIClient {
        APIClient(baseURL: server) { request in
            let answer = self.lock.withLock {
                self.seen.append(request)
                return self.answers.count > 1 ? self.answers.removeFirst() : self.answers[0]
            }
            switch answer {
            case .reply(let status, let body):
                return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            case .fail(let code): throw URLError(code)
            }
        }
    }
}

@MainActor
final class OutboxTests {
    private let store = OutboxStore(folder: .temporaryDirectory.appending(path: "outbox-\(UUID().uuidString)"))

    deinit { try? FileManager.default.removeItem(at: store.folder) }

    private func outbox(_ script: Script, _ session: Session = anna, retry: Duration = .seconds(600)) -> Outbox {
        Outbox(session: SessionModel(api: script.client, store: MemoryStore(session)), store: store) { _ in retry }
    }

    private func order(_ status: String = "assigned", version: Int = 1) throws -> Order {
        try APIClient.decoder.decode(Order.self, from: Data(orderBody(status: status, version: version).utf8))
    }

    private func key(_ request: URLRequest) -> String? { request.value(forHTTPHeaderField: "Idempotency-Key") }

    @Test func actionIsSentAndLeavesTheQueue() async throws {
        let script = Script(.reply(200, orderBody(status: "accepted", version: 2)))
        let outbox = outbox(script)
        try outbox.perform(.accepted, on: order())
        #expect(outbox.current(try order()).status == .accepted, "the screen must not wait for the server")
        await outbox.finishSending()
        #expect(outbox.actions.isEmpty && outbox.lastError == nil && outbox.revision == 1)
        #expect(outbox.current(try order()).version == 2)
        #expect(String(decoding: script.requests[0].httpBody!, as: UTF8.self) == #"{"status":"accepted","version":1}"#)
    }

    @Test func actionSurvivesARestartWithTheSameKey() async throws {
        let offline = Script(.fail(.notConnectedToInternet))
        let first = outbox(offline)
        try first.perform(.accepted, on: order())
        await first.finishSending()
        #expect(first.lastError == .offline && first.actions.count == 1)

        let online = Script(.reply(200, orderBody(status: "accepted", version: 2)))
        let second = outbox(online)
        #expect(second.hasActions(for: "o-1"))
        second.sync()
        await second.finishSending()
        #expect(second.actions.isEmpty)
        #expect(key(offline.requests[0]) != nil && key(offline.requests[0]) == key(online.requests[0]))
        #expect(offline.requests[0].httpBody == online.requests[0].httpBody)
    }

    @Test func retriesByItselfWithTheSameKey() async throws {
        let script = Script(.reply(503, errorBody("injected_fault")), .fail(.timedOut), .reply(200, orderBody(status: "accepted", version: 2)))
        let outbox = outbox(script, retry: .milliseconds(1))
        try outbox.perform(.accepted, on: order())
        for _ in 0..<500 where !outbox.actions.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(outbox.actions.isEmpty)
        #expect(Set(script.requests.map(key)).count == 1 && script.requests.count == 3)
    }

    @Test func wholeDeliveryWithoutConnection() async throws {
        let script = Script(.fail(.notConnectedToInternet))
        let outbox = outbox(script)
        try outbox.perform(.accepted, on: order())
        try outbox.perform(.pickedUp, on: order())
        try outbox.perform(.delivered, on: order())
        #expect(outbox.actions.count == 2, "delivered without a photo")
        try outbox.addPhoto(Data("jpeg".utf8), to: "o-1")
        try outbox.perform(.delivered, on: order())
        #expect(outbox.actions.map(\.version) == [1, 2, 3])
        #expect(outbox.current(try order()).status == .delivered && !outbox.hasDraft(for: "o-1"))
        await outbox.finishSending()

        script.then(
            .reply(200, orderBody(status: "accepted", version: 2)), .reply(200, orderBody(status: "picked_up", version: 3)),
            .reply(200, orderBody(status: "picked_up", version: 3)), .reply(200, orderBody(status: "delivered", version: 4))
        )
        outbox.sync()
        await outbox.finishSending()
        #expect(script.calls.suffix(4) == ["POST status", "POST status", "PUT photo", "POST status"])
        #expect(outbox.actions.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path) == ["state.json"], "the photo is left on the phone")
    }

    @Test func doubleTapIsOneAction() async throws {
        let outbox = outbox(Script(.fail(.notConnectedToInternet)))
        try outbox.perform(.accepted, on: order())
        try outbox.perform(.accepted, on: order())
        #expect(outbox.actions.count == 1)
        await outbox.finishSending()
    }

    @Test func photoIsNotUploadedTwice() async throws {
        let picked = orderBody(status: "picked_up", version: 3)
        let script = Script(.reply(200, picked), .fail(.timedOut))
        let outbox = outbox(script)
        try outbox.addPhoto(Data("jpeg".utf8), to: "o-1")
        try outbox.perform(.delivered, on: order("picked_up", version: 3))
        await outbox.finishSending()
        script.then(.reply(200, orderBody(status: "delivered", version: 4)))
        outbox.sync()
        await outbox.finishSending()
        #expect(script.calls == ["PUT photo", "POST status", "POST status"])
    }

    @Test func cancelledOrderDropsItsActionsAndTellsTheCourier() async throws {
        let conflict = #"{"error":{"code":"version_conflict","message":"text"},"order":\#(orderBody(status: "cancelled", version: 2))}"#
        let script = Script(.fail(.notConnectedToInternet))
        let first = outbox(script)
        try first.perform(.accepted, on: order())
        try first.perform(.pickedUp, on: order())
        await first.finishSending()
        script.then(.reply(409, conflict))
        first.sync()
        await first.finishSending()
        #expect(script.requests.count == 2, "a refused action was repeated")

        let restarted = outbox(script)
        #expect(restarted.actions.isEmpty)
        #expect(restarted.rejection(for: "o-1")?.message == "Диспетчер отменил заказ. «Принят» не отправлено")
        #expect(first.current(try order()).status == .cancelled)
        restarted.dismissRejection(for: "o-1")
        #expect(outbox(script).rejections.isEmpty)
    }

    @Test func refusedDeliveryKeepsThePhoto() async throws {
        let conflict = #"{"error":{"code":"version_conflict","message":"text"},"order":\#(orderBody(status: "picked_up", version: 5))}"#
        let script = Script(.reply(200, orderBody(status: "picked_up", version: 3)), .reply(409, conflict))
        let outbox = outbox(script)
        try outbox.addPhoto(Data("jpeg".utf8), to: "o-1")
        try outbox.perform(.delivered, on: order("picked_up", version: 3))
        await outbox.finishSending()
        #expect(outbox.draft(for: "o-1") == Data("jpeg".utf8))
        #expect(outbox.rejection(for: "o-1") != nil)
    }

    @Test func expiredSessionKeepsTheQueue() async throws {
        let outbox = outbox(Script(.reply(401, errorBody("token_expired"))))
        try outbox.perform(.accepted, on: order())
        await outbox.finishSending()
        #expect(outbox.actions.isEmpty, "nobody is signed in")
        #expect(outbox.state.actions.count == 1)
    }

    @Test func anotherCourierDoesNotSeeTheQueue() async throws {
        let first = outbox(Script(.fail(.notConnectedToInternet)))
        try first.addPhoto(Data("jpeg".utf8), to: "o-2")
        try first.perform(.accepted, on: order())
        await first.finishSending()

        let boris = Session(token: "t-2", courier: Courier(id: "c-2", name: "Борис"), baseURL: server)
        let script = Script(.fail(.timedOut))
        let second = outbox(script, boris)
        second.sync()
        await second.finishSending()
        #expect(second.actions.isEmpty && !second.hasDraft(for: "o-2") && script.requests.isEmpty)
        #expect(outbox(script).actions.count == 1)
    }

    @Test func oneFailingOrderDoesNotHoldUpOthers() async throws {
        let outbox = outbox(Script(.reply(503, errorBody("injected_fault")), .reply(200, orderBody(id: "o-2", status: "accepted", version: 2))))
        try outbox.perform(.accepted, on: order())
        let other = try APIClient.decoder.decode(Order.self, from: Data(orderBody(id: "o-2").utf8))
        try outbox.perform(.accepted, on: other)
        await outbox.finishSending()
        #expect(outbox.actions.map(\.orderID) == ["o-1"])
    }

    @Test func appliedActionIsNotCountedTwice() async throws {
        let outbox = outbox(Script(.fail(.timedOut)))
        try outbox.perform(.accepted, on: order())
        await outbox.finishSending()
        // The server did it, only the answer got lost. The list already has the new version.
        #expect(outbox.current(try order("accepted", version: 2)).version == 2)
    }

    @Test func freshListReplacesOldAnswers() async throws {
        let script = Script(.reply(200, orderBody(status: "accepted", version: 2)), .reply(200, #"{"orders":[\#(orderBody())]}"#))
        let outbox = outbox(script)
        try outbox.perform(.accepted, on: order())
        await outbox.finishSending()
        // The training server was restarted and everything is back to version 1.
        let orders = try await outbox.orders()
        #expect(outbox.current(orders[0]).status == .assigned)
    }

    @Test func brokenFileIsSetAside() throws {
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: store.folder.appending(path: "state.json"))
        #expect(outbox(Script(.fail(.timedOut))).state == OutboxState())
        let files = try FileManager.default.contentsOfDirectory(atPath: store.folder.path)
        #expect(files.count == 1 && files[0].hasPrefix("broken-"))
    }

    @Test func actionThatCannotBeSavedIsNotShown() throws {
        // A file where the folder should be.
        try Data().write(to: store.folder)
        let outbox = outbox(Script(.fail(.timedOut)))
        #expect(throws: (any Error).self) { try outbox.perform(.accepted, on: order()) }
        #expect(outbox.actions.isEmpty)
    }
}
