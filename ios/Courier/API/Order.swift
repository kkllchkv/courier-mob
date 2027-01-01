import Foundation

struct Order: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let number: String
    var status: OrderStatus
    var version: Int
    let customer: String
    let phone: String
    let address: String
    let lat: Double
    let lon: Double
    let comment: String
    var failureReason: String?
    var hasPhoto: Bool
    let createdAt: Date
    let updatedAt: Date
}

enum OrderStatus: String, Codable, Sendable {
    case assigned, accepted, delivered, failed, cancelled
    case pickedUp = "picked_up"
    /// A status this version of the app does not know must not break the list.
    case unknown

    init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }

    /// What the courier can do next. Only the dispatcher cancels.
    var next: [OrderStatus] {
        switch self {
        case .assigned: [.accepted]
        case .accepted: [.pickedUp]
        case .pickedUp: [.delivered, .failed]
        case .delivered, .failed, .cancelled, .unknown: []
        }
    }

    var isFinal: Bool { self == .delivered || self == .failed || self == .cancelled }

    var title: String {
        switch self {
        case .assigned: "Назначен"
        case .accepted: "Принят"
        case .pickedUp: "Забран"
        case .delivered: "Доставлен"
        case .failed: "Не доставлен"
        case .cancelled: "Отменён"
        case .unknown: "Неизвестный статус"
        }
    }

    var symbol: String {
        switch self {
        case .assigned: "tray"
        case .accepted: "hand.thumbsup"
        case .pickedUp: "shippingbox"
        case .delivered: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        case .cancelled: "xmark.circle"
        case .unknown: "questionmark.circle"
        }
    }
}
