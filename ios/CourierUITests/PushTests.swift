import XCTest

/// A test cannot send a push itself: run ios/push-loop.sh next to it and set COURIER_PUSHES=1.
@MainActor
final class PushTests: AppTestCase {
    func testTapOpensTheOrderInEveryState() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["COURIER_PUSHES"] == "1", "nobody sends pushes")
        let app = XCUIApplication()
        app.launchArguments = ["-baseURL", server, "-resetSession", "YES"]
        app.launch()
        try await signIn(app)
        XCTAssertTrue(find(app, "orders.row.o-2").waitForExistence(timeout: timeout))
        try await control("orders/o-2/cancel")
        find(app, "orders.pushAllow").tap()
        answer("Allow")
        XCTAssertTrue(find(app, "orders.pushAllow").waitForNonExistence(timeout: timeout))

        // Open: the list changes by itself, the tap opens the order.
        waitFor(find(app, "orders.row.o-2"), "label CONTAINS %@", "Отменён")
        tapBanner("13-push-open")
        waitFor(find(app, "order.number"), "value == %@", "K-0002")

        // In the background.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(find(app, "orders.row.o-2").waitForExistence(timeout: timeout))
        XCUIDevice.shared.press(.home)
        tapBanner("14-push-background")
        waitFor(find(app, "order.number"), "value == %@", "K-0002")

        // Closed. The system starts the app itself, without the launch arguments of the test.
        app.terminate()
        tapBanner("15-push-closed")
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: timeout))
        waitFor(find(app, "order.number"), "value == %@", "K-0002")
    }

    private func tapBanner(_ name: String) {
        let banner = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'NotificationShortLookView' OR label CONTAINS 'Заказ отменён'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: timeout))
        screenshot(name)
        banner.tap()
    }
}
