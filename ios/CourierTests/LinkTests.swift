import Foundation
import Testing
@testable import Courier

@MainActor
struct LinkTests {
    @Test(arguments: [
        ("courier://orders", Link.orders), ("courier://orders/", .orders), ("COURIER://Orders/o-1", .order("o-1")),
        ("courier://orders/o-1/?from=push", .order("o-1")),
    ])
    func opens(text: String, link: Link) throws {
        #expect(Link(try #require(URL(string: text))) == link)
    }

    @Test(arguments: [
        "https://orders/o-1", "courier://customers/1", "courier:orders", "courier://orders/o-1/photo",
        "courier://orders/..", "courier://orders/o%2F1", "courier://orders/%D0%B0",
    ])
    func refuses(text: String) throws {
        #expect(Link(try #require(URL(string: text))) == nil)
    }

    private let order = URL(string: "courier://orders/o-1")!

    @Test func linkWaitsForTheLogin() {
        let router = Router(session: SessionModel(api: client(200, ""), store: MemoryStore()))
        router.open(order)
        router.signedIn("c-1")
        #expect(router.path == ["o-1"] && router.reloads == 1)
    }

    @Test func orderIsReopenedOnlyForTheSameCourier() {
        let router = Router(session: SessionModel(api: client(200, ""), store: MemoryStore(anna)))
        router.signedIn("c-1")
        router.open(order)
        // The session expired and the same courier came back.
        router.signedIn("c-1")
        #expect(router.path == ["o-1"])
        router.signedIn("c-2")
        #expect(router.path.isEmpty)
    }

    @Test func logoutClosesTheOrderAndABadLinkDoesNot() {
        let router = Router(session: SessionModel(api: client(200, ""), store: MemoryStore(anna)))
        router.open(order)
        router.open(URL(string: "courier://nowhere")!)
        #expect(router.isLinkRefused && router.path == ["o-1"])
        router.signedOut()
        #expect(router.path.isEmpty)
    }

    @Test(arguments: [
        (4.0, true, "0 м"), (347, true, "350 м"), (994, true, "990 м"), (996, true, "1,0 км"), (1240, true, "1,2 км"),
        (9949, true, "9,9 км"), (9951, true, "10 км"), (1_234_567, true, "1235 км"),
        (120, false, "Около 1 км"), (3400, false, "Около 3 км"),
    ])
    func distanceText(meters: Double, isPrecise: Bool, text: String) {
        #expect(Distance.text(meters: meters, isPrecise: isPrecise) == text)
    }
}
