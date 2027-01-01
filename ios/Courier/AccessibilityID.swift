/// Identifiers for UI tests. The list is a contract: docs/accessibility-ids.md.
enum AccessibilityID {
    enum Login {
        static let title = "login.title"
        static let notice = "login.notice"
        static let link = "login.link"
        static let login = "login.login"
        static let password = "login.password"
        static let error = "login.error"
        static let submit = "login.submit"
        static let progress = "login.progress"
        static let server = "login.server"
        static let version = "login.version"
    }

    enum Orders {
        static let list = "orders.list"
        static let loading = "orders.loading"
        static let empty = "orders.empty"
        static let error = "orders.error"
        static let retry = "orders.retry"
        static let logout = "orders.logout"
        static let logoutConfirm = "orders.logoutConfirm"
        static let queue = "orders.queue"
        static let queueSend = "orders.queueSend"
        static let pushAllow = "orders.pushAllow"
        static let pushDenied = "orders.pushDenied"
        static let pushSettings = "orders.pushSettings"
        static func row(_ orderID: String) -> String { "orders.row.\(orderID)" }
    }

    enum Order {
        static let list = "order.list"
        static let loading = "order.loading"
        static let error = "order.error"
        static let retry = "order.retry"
        static let number = "order.number"
        static let status = "order.status"
        static let failureReason = "order.failureReason"
        static let photo = "order.photo"
        static let customer = "order.customer"
        static let phone = "order.phone"
        static let address = "order.address"
        static let coordinates = "order.coordinates"
        static let distance = "order.distance"
        static let distanceAllow = "order.distanceAllow"
        static let distanceLoading = "order.distanceLoading"
        static let distanceError = "order.distanceError"
        static let distanceApproximate = "order.distanceApproximate"
        static let distanceDenied = "order.distanceDenied"
        static let distanceSettings = "order.distanceSettings"
        static let comment = "order.comment"
        static let id = "order.id"
        static let version = "order.version"
        static let createdAt = "order.createdAt"
        static let updatedAt = "order.updatedAt"
        static let pending = "order.pending"
        static let actionError = "order.actionError"
        static let accept = "order.accept"
        static let pickUp = "order.pickUp"
        static let deliver = "order.deliver"
        static let fail = "order.fail"
        static let camera = "order.camera"
        static let library = "order.library"
        static let photoDraft = "order.photoDraft"
        static let cameraDenied = "order.cameraDenied"
        static let openSettings = "order.openSettings"
    }

    enum Link {
        static let refused = "link.refused"
        static let dismiss = "link.dismiss"
    }

    enum Failure {
        static let reason = "failure.reason"
        static let submit = "failure.submit"
        static let cancel = "failure.cancel"
        static func suggestion(_ number: Int) -> String { "failure.suggestion.\(number)" }
    }

    enum Rejection {
        static func message(_ orderID: String) -> String { "rejection.message.\(orderID)" }
        static func dismiss(_ orderID: String) -> String { "rejection.dismiss.\(orderID)" }
    }
}
