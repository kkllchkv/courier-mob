package com.kkllchkv.courier.outbox

import com.kkllchkv.courier.api.OrderStatus
import kotlinx.serialization.Serializable

/** A change of status that the server has not confirmed yet. */
@Serializable
data class PendingAction(
    /** Also the Idempotency-Key: made once, the same for every retry. */
    val id: String,
    val owner: String,
    val orderId: String,
    val orderNumber: String,
    val status: OrderStatus,
    /** The version the courier saw. The server refuses the action if the order has changed since. */
    val version: Int,
    val reason: String? = null,
    val photo: String? = null,
    val photoSent: Boolean = false,
)

/** A photo taken for an order that is not closed yet. */
@Serializable
data class PhotoDraft(val owner: String, val orderId: String, val file: String)

/** An action the server refused. Kept until the courier has read it. */
@Serializable
data class Rejection(val owner: String, val orderId: String, val orderNumber: String, val message: String)

/** Everything that must survive a restart. Holds no customer data. */
@Serializable
data class OutboxState(
    val schema: Int = 1,
    val actions: List<PendingAction> = emptyList(),
    val drafts: List<PhotoDraft> = emptyList(),
    val rejections: List<Rejection> = emptyList(),
) {
    val photos: Set<String> get() = (actions.mapNotNull { it.photo } + drafts.map { it.file }).toSet()
}
