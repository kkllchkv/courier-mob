import XCTest

/// One pass through the app against a real backend started with -test-api.
@MainActor
final class SmokeTests: XCTestCase {
    /// Simulators on GitHub are slow.
    private let timeout: TimeInterval = 60
    private let server = ProcessInfo.processInfo.environment["COURIER_BASE_URL"] ?? "http://127.0.0.1:8080"

    override func setUp() async throws {
        continueAfterFailure = false
        try await control("reset")
    }

    func testLoginListAndOrder() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["-baseURL", server, "-resetSession", "YES"]
        app.launch()

        let login = find(app, "login.login")
        XCTAssertTrue(login.waitForExistence(timeout: timeout))
        screenshot("1-login")
        login.tap()
        login.typeText("anna")
        find(app, "login.password").tap()
        find(app, "login.password").typeText("wrong\n")
        XCTAssertTrue(find(app, "login.error").waitForExistence(timeout: timeout))
        screenshot("2-login-error")

        let password = find(app, "login.password")
        password.tap()
        password.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "courier-1\n")
        XCTAssertTrue(find(app, "orders.row.o-1").waitForExistence(timeout: timeout))
        XCTAssertTrue(find(app, "orders.row.o-2").exists)
        try await closePasswordOffer(app)
        XCTAssertFalse(find(app, "orders.row.o-3").exists, "another courier's order is visible")
        screenshot("3-orders")

        // A failed refresh keeps the list, "retry" brings the new status.
        try await control("orders/o-2/cancel")
        try await control("faults", #"{"status":503,"count":1}"#)
        let first = find(app, "orders.row.o-1")
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)),
                // A fast drag on a slow simulator starts with a jump, and the list then does not refresh.
                withVelocity: .slow,
                thenHoldForDuration: 0.5
            )
        XCTAssertTrue(find(app, "orders.error").waitForExistence(timeout: timeout))
        XCTAssertTrue(first.exists, "a failed refresh hid the orders")
        screenshot("4-refresh-error")
        find(app, "orders.retry").tap()
        XCTAssertTrue(find(app, "orders.error").waitForNonExistence(timeout: timeout))
        XCTAssertTrue(find(app, "orders.row.o-2").label.contains("Отменён"))

        // The session survives a restart.
        app.terminate()
        app.launchArguments = ["-baseURL", server]
        app.launch()
        XCTAssertTrue(find(app, "orders.row.o-1").waitForExistence(timeout: timeout))

        find(app, "orders.row.o-1").tap()
        let customer = find(app, "order.customer")
        XCTAssertTrue(customer.waitForExistence(timeout: timeout))
        XCTAssertEqual(customer.label, "Клиент")
        XCTAssertEqual(customer.value as? String, "Мария")
        screenshot("5-order")

        app.navigationBars.buttons.firstMatch.tap()
        find(app, "orders.logout").tap()
        XCTAssertTrue(find(app, "login.submit").waitForExistence(timeout: timeout))
    }

    /// The server fails, the app is closed, and the actions still arrive.
    func testDeliveryThroughTheQueue() async throws {
        let app = XCUIApplication()
        app.launchArguments = ["-baseURL", server, "-resetSession", "YES", "-fakeCamera", "YES"]
        app.launch()
        XCTAssertTrue(find(app, "login.login").waitForExistence(timeout: timeout))
        find(app, "login.login").tap()
        find(app, "login.login").typeText("anna")
        find(app, "login.password").tap()
        find(app, "login.password").typeText("courier-1\n")
        XCTAssertTrue(find(app, "orders.row.o-1").waitForExistence(timeout: timeout))
        try await closePasswordOffer(app)
        find(app, "orders.row.o-1").tap()
        XCTAssertTrue(find(app, "order.accept").waitForExistence(timeout: timeout))

        try await control("faults", #"{"status":503,"count":1000}"#)
        find(app, "order.accept").tap()
        XCTAssertTrue(find(app, "order.pending").waitForExistence(timeout: timeout))
        tapWhenEnabled(find(app, "order.pickUp"))
        XCTAssertTrue(find(app, "order.camera").waitForExistence(timeout: timeout))
        XCTAssertFalse(find(app, "order.deliver").isEnabled, "delivered without a photo")
        tapWhenEnabled(find(app, "order.camera"))
        XCTAssertTrue(find(app, "order.photoDraft").waitForExistence(timeout: timeout))
        screenshot("6-photo")
        scrollTo(app, "order.deliver")
        tapWhenEnabled(find(app, "order.deliver"))
        XCTAssertTrue(find(app, "order.camera").waitForNonExistence(timeout: timeout))
        screenshot("7-delivered-offline")

        app.terminate()
        app.launchArguments = ["-baseURL", server]
        app.launch()
        XCTAssertTrue(find(app, "orders.queue").waitForExistence(timeout: timeout))
        XCTAssertTrue(find(app, "orders.queue").label.contains("3"))
        screenshot("8-queue-after-restart")

        // One last fault, so that the button or the retry sends the rest.
        try await control("faults", #"{"status":503,"count":1}"#)
        XCTAssertTrue(find(app, "orders.queue").waitForNonExistence(timeout: timeout * 2))
        let row = find(app, "orders.row.o-1")
        XCTAssertTrue(row.waitForExistence(timeout: timeout))
        XCTAssertTrue(row.label.contains("Доставлен"), row.label)
        XCTAssertFalse(row.label.contains("Ждёт"), row.label)
        screenshot("9-delivered")
    }

    /// iOS offers to save the password a few seconds after the login. Until it is closed, taps miss the app.
    /// There may be no offer: that depends on the iOS version and the settings.
    private func closePasswordOffer(_ app: XCUIApplication) async throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var seen = false
        for _ in 0..<30 {
            let offer = [app.buttons["Not Now"], springboard.buttons["Not Now"]].first { $0.exists }
            if let offer {
                seen = true
                // A tap while the window is still moving in does nothing, so it is repeated.
                if offer.isHittable { offer.tap() }
            } else if seen {
                return
            }
            try await Task.sleep(for: .seconds(1))
        }
        XCTAssertFalse(seen, "the offer to save the password does not close")
    }

    private func tapWhenEnabled(_ element: XCUIElement) {
        let enabled = expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: element)
        wait(for: [enabled], timeout: timeout)
        element.tap()
    }

    private func scrollTo(_ app: XCUIApplication, _ id: String) {
        for _ in 0..<5 where !find(app, id).isHittable { app.swipeUp() }
    }

    /// Calls a /test route of the backend.
    private func control(_ path: String, _ body: String = "") async throws {
        var request = URLRequest(url: URL(string: "\(server)/test/\(path)")!)
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertTrue((200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0), path)
    }

    private func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
