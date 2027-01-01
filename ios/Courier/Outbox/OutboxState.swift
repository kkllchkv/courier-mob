import Foundation

/// A change of status that the server has not confirmed yet.
struct PendingAction: Codable, Equatable, Identifiable, Sendable {
    /// Also the Idempotency-Key: made once, the same for every retry.
    let id: String
    let owner: String
    let orderID: String
    let orderNumber: String
    let status: OrderStatus
    /// The version the courier saw. The server refuses the action if the order has changed since.
    let version: Int
    var reason: String?
    var photo: String?
    var photoSent = false
}

/// A photo taken for an order that is not closed yet.
struct PhotoDraft: Codable, Equatable, Sendable {
    let owner: String
    let orderID: String
    let file: String
}

/// An action the server refused. Kept until the courier has read it.
struct Rejection: Codable, Equatable, Identifiable, Sendable {
    let owner: String
    let orderID: String
    let orderNumber: String
    let message: String

    var id: String { orderID }
}

/// Everything that must survive a restart. Holds no customer data.
struct OutboxState: Codable, Equatable, Sendable {
    var schema = 1
    var actions: [PendingAction] = []
    var drafts: [PhotoDraft] = []
    var rejections: [Rejection] = []
}
