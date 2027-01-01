import Foundation

/// A place in the app that a link can open: `courier://orders` or `courier://orders/o-1`.
enum Link: Equatable, Sendable {
    case orders
    case order(String)

    /// Anyone can send a link, so everything unexpected is refused.
    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "courier", url.host()?.lowercased() == "orders" else { return nil }
        let parts = url.path(percentEncoded: true).split(separator: "/")
        switch parts.count {
        case 0: self = .orders
        // The id becomes a part of the request path, so only plain characters are allowed.
        case 1 where parts[0].wholeMatch(of: /[A-Za-z0-9_-]{1,64}/) != nil: self = .order(String(parts[0]))
        default: return nil
        }
    }
}
