package com.kkllchkv.courier.api

import kotlin.time.Instant
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder

@Serializable
data class Order(
    val id: String,
    val number: String,
    val status: OrderStatus,
    val version: Int,
    val customer: String,
    val phone: String,
    val address: String,
    val lat: Double,
    val lon: Double,
    val comment: String,
    @SerialName("failure_reason") val failureReason: String? = null,
    @SerialName("has_photo") val hasPhoto: Boolean,
    @SerialName("created_at") val createdAt: Instant,
    @SerialName("updated_at") val updatedAt: Instant,
)

@Serializable(with = OrderStatusSerializer::class)
enum class OrderStatus(val code: String, val title: String) {
    Assigned("assigned", "Назначен"),
    Accepted("accepted", "Принят"),
    PickedUp("picked_up", "Забран"),
    Delivered("delivered", "Доставлен"),
    Failed("failed", "Не доставлен"),
    Cancelled("cancelled", "Отменён"),

    /** A status this version of the app does not know must not break the list. */
    Unknown("unknown", "Неизвестный статус");

    /** What the courier can do next. Only the dispatcher cancels. */
    val next: List<OrderStatus>
        get() = when (this) {
            Assigned -> listOf(Accepted)
            Accepted -> listOf(PickedUp)
            PickedUp -> listOf(Delivered, Failed)
            Delivered, Failed, Cancelled, Unknown -> emptyList()
        }

    val isFinal: Boolean get() = this == Delivered || this == Failed || this == Cancelled
}

object OrderStatusSerializer : KSerializer<OrderStatus> {
    override val descriptor = PrimitiveSerialDescriptor("OrderStatus", PrimitiveKind.STRING)

    override fun serialize(encoder: Encoder, value: OrderStatus) = encoder.encodeString(value.code)

    override fun deserialize(decoder: Decoder): OrderStatus {
        val code = decoder.decodeString()
        return OrderStatus.entries.firstOrNull { it.code == code } ?: OrderStatus.Unknown
    }
}
