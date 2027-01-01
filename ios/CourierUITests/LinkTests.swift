import CoreLocation
import XCTest

@MainActor
final class LinkTests: AppTestCase {
    func testLinksAndDistance() async throws {
        // About 1.1 km to the north of o-1.
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 55.7658, longitude: 37.6173))
        let app = XCUIApplication()

        // The app is closed and nobody is signed in: the order waits for the login.
        app.launchArguments = ["-baseURL", server, "-resetSession", "YES"]
        app.open(URL(string: "courier://orders/o-2")!)
        XCTAssertTrue(find(app, "login.link").waitForExistence(timeout: timeout))
        screenshot("10-link-login")
        try await signIn(app)
        waitFor(find(app, "order.number"), "value == %@", "K-0002")

        // The app is running: another order replaces the open one.
        openWhileRunning("courier://orders/o-1")
        waitFor(find(app, "order.number"), "value == %@", "K-0001")

        scrollTo(app, "order.distanceAllow")
        find(app, "order.distanceAllow").tap()
        answer("Allow While Using App")
        waitFor(find(app, "order.distance"), "value == %@", "1,1 км")
        screenshot("11-distance")
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 55.7568, longitude: 37.6173))
        waitFor(find(app, "order.distance"), "value == %@", "110 м")

        // Another courier's order looks like a missing one.
        openWhileRunning("courier://orders/o-3")
        XCTAssertTrue(find(app, "order.error").waitForExistence(timeout: timeout))

        // `open` of an application always starts it anew.
        app.launchArguments = ["-baseURL", server]
        app.open(URL(string: "courier://customers/1")!)
        XCTAssertTrue(find(app, "link.refused").waitForExistence(timeout: timeout))
        screenshot("12-link-refused")
        find(app, "link.dismiss").tap()
        XCTAssertTrue(find(app, "link.dismiss").waitForNonExistence(timeout: timeout))
    }

    private func openWhileRunning(_ link: String) {
        XCUIDevice.shared.system.open(URL(string: link)!)
        // iOS may ask whether to open the app.
        let confirm = springboard.buttons["Open"]
        if confirm.waitForExistence(timeout: 10) { confirm.tap() }
    }
}
