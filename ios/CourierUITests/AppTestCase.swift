import XCTest

/// Common steps. The backend must be running with -test-api, every test resets its data.
@MainActor
class AppTestCase: XCTestCase {
    /// Simulators on GitHub are slow.
    let timeout: TimeInterval = 60
    let server = ProcessInfo.processInfo.environment["COURIER_BASE_URL"] ?? "http://127.0.0.1:8080"
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() async throws {
        continueAfterFailure = false
        try await control("reset")
    }

    func signIn(_ app: XCUIApplication) async throws {
        XCTAssertTrue(find(app, "login.login").waitForExistence(timeout: timeout))
        find(app, "login.login").tap()
        find(app, "login.login").typeText("anna")
        find(app, "login.password").tap()
        find(app, "login.password").typeText("courier-1\n")
        XCTAssertTrue(find(app, "login.submit").waitForNonExistence(timeout: timeout))
        try await closePasswordOffer(app)
    }

    /// Answers a question of the system, for example about location.
    func answer(_ button: String) {
        let button = springboard.buttons[button]
        XCTAssertTrue(button.waitForExistence(timeout: timeout))
        button.tap()
    }

    func waitFor(_ element: XCUIElement, _ format: String, _ value: String) {
        let matches = expectation(for: NSPredicate(format: "exists == true AND " + format, value), evaluatedWith: element)
        wait(for: [matches], timeout: timeout)
    }

    /// iOS offers to save the password a few seconds after the login. Until it is closed, taps miss the app.
    /// There may be no offer: that depends on the iOS version and the settings.
    func closePasswordOffer(_ app: XCUIApplication) async throws {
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

    func tapWhenEnabled(_ element: XCUIElement) {
        let enabled = expectation(for: NSPredicate(format: "exists == true AND enabled == true"), evaluatedWith: element)
        wait(for: [enabled], timeout: timeout)
        element.tap()
    }

    func scrollTo(_ app: XCUIApplication, _ id: String) {
        for _ in 0..<5 where !find(app, id).isHittable { app.swipeUp() }
    }

    /// Calls a /test route of the backend.
    func control(_ path: String, _ body: String = "") async throws {
        var request = URLRequest(url: URL(string: "\(server)/test/\(path)")!)
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertTrue((200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0), path)
    }

    func find(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
