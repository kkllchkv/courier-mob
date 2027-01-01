package com.kkllchkv.courier.screens

import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId

/** Identifiers for UI tests. The list is a contract: docs/accessibility-ids.md. */
object Ids {
    object Login {
        const val TITLE = "login.title"
        const val NOTICE = "login.notice"
        const val LOGIN = "login.login"
        const val PASSWORD = "login.password"
        const val ERROR = "login.error"
        const val SUBMIT = "login.submit"
        const val PROGRESS = "login.progress"
        const val SERVER = "login.server"
        const val VERSION = "login.version"
    }

    object Orders {
        const val LIST = "orders.list"
        const val LOADING = "orders.loading"
        const val EMPTY = "orders.empty"
        const val ERROR = "orders.error"
        const val RETRY = "orders.retry"
        const val LOGOUT = "orders.logout"
        const val LOGOUT_CONFIRM = "orders.logoutConfirm"
        const val LOGOUT_CANCEL = "orders.logoutCancel"
        const val QUEUE = "orders.queue"
        const val QUEUE_SEND = "orders.queueSend"
        fun row(orderId: String) = "orders.row.$orderId"
    }

    object Order {
        const val BACK = "order.back"
        const val LIST = "order.list"
        const val LOADING = "order.loading"
        const val ERROR = "order.error"
        const val RETRY = "order.retry"
        const val NUMBER = "order.number"
        const val STATUS = "order.status"
        const val FAILURE_REASON = "order.failureReason"
        const val PHOTO = "order.photo"
        const val CUSTOMER = "order.customer"
        const val PHONE = "order.phone"
        const val ADDRESS = "order.address"
        const val COORDINATES = "order.coordinates"
        const val COMMENT = "order.comment"
        const val ID = "order.id"
        const val VERSION = "order.version"
        const val CREATED_AT = "order.createdAt"
        const val UPDATED_AT = "order.updatedAt"
        const val PENDING = "order.pending"
        const val ACTION_ERROR = "order.actionError"
        const val ACCEPT = "order.accept"
        const val PICK_UP = "order.pickUp"
        const val DELIVER = "order.deliver"
        const val FAIL = "order.fail"
        const val CAMERA = "order.camera"
        const val LIBRARY = "order.library"
        const val PHOTO_DRAFT = "order.photoDraft"
        const val CAMERA_DENIED = "order.cameraDenied"
        const val OPEN_SETTINGS = "order.openSettings"
    }

    object Failure {
        const val REASON = "failure.reason"
        const val SUBMIT = "failure.submit"
        const val CANCEL = "failure.cancel"
        fun suggestion(number: Int) = "failure.suggestion.$number"
    }

    object Rejection {
        fun message(orderId: String) = "rejection.message.$orderId"
        fun dismiss(orderId: String) = "rejection.dismiss.$orderId"
    }
}

/** Shows test tags to UiAutomator and Appium as resource-id. Each window, a dialog included, needs its own call. */
fun Modifier.idsForTests() = semantics { testTagsAsResourceId = true }
