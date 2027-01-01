package com.kkllchkv.courier.outbox

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.api.Order
import com.kkllchkv.courier.api.OrderStatus
import com.kkllchkv.courier.session.SessionModel
import com.kkllchkv.courier.session.SignedOutException
import java.io.IOException
import java.util.UUID
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The queue of the courier's actions. An action is saved on the phone first and sent after that,
 * so it survives a lost connection, an expired session and a restart.
 * Used on the main thread only.
 */
class Outbox(
    private val session: SessionModel,
    private val store: OutboxStore,
    private val scope: CoroutineScope,
    private val retryDelay: (Int) -> Duration = { minOf(60, 1 shl minOf(it, 6)).seconds },
    private val log: (String, Throwable) -> Unit = { _, _ -> },
) {
    var state by mutableStateOf(OutboxState())
        private set
    var isSending by mutableStateOf(false)
        private set

    /** Why the last attempt stopped, until the next success. */
    var lastError: ApiError? by mutableStateOf(null)
        private set

    /** Grows with every answer about an order: screens reload on it. */
    var revision by mutableIntStateOf(0)
        private set

    /** Orders from answers to actions, until a list loaded later replaces them. */
    private var answers: Map<String, Order> by mutableStateOf(emptyMap())
    private var retry: Job? = null
    private var failures = 0

    init {
        try {
            state = store.load()
        } catch (e: Exception) {
            log("cannot read the queue", e)
        }
    }

    // What the courier sees

    /** Actions of the signed-in courier only: another one on the same phone must not see them. */
    val actions: List<PendingAction> get() = state.actions.filter { it.owner == owner }
    val rejections: List<Rejection> get() = state.rejections.filter { it.owner == owner }

    fun hasActions(orderId: String) = actions.any { it.orderId == orderId }

    fun rejection(orderId: String) = rejections.firstOrNull { it.orderId == orderId }

    /** The name of the photo file, see [photo]. */
    fun draft(orderId: String): String? =
        state.drafts.firstOrNull { it.owner == owner && it.orderId == orderId }?.file

    fun photo(file: String): ByteArray? = try {
        store.photo(file)
    } catch (_: IOException) {
        null
    }

    /** The order as it will be once the queue is sent. */
    fun current(loaded: Order): Order {
        var order = answers[loaded.id]?.takeIf { it.version > loaded.version } ?: loaded
        for (action in actions) {
            // An action with an older version is already applied: only its answer got lost.
            if (action.orderId != order.id || action.version != order.version) continue
            order = order.copy(
                status = action.status,
                version = order.version + 1,
                failureReason = action.reason,
                hasPhoto = order.hasPhoto || action.status == OrderStatus.Delivered,
            )
        }
        return order
    }

    // What the courier does

    /** Throws [IOException] if the action cannot be saved on the phone. */
    fun perform(status: OrderStatus, loaded: Order, reason: String? = null) {
        val order = current(loaded)
        val owner = owner ?: return
        // The second tap of a double tap finds the status already changed.
        if (status !in order.status.next) return
        val photo = if (status == OrderStatus.Delivered) draft(order.id) else null
        if (status == OrderStatus.Delivered && photo == null && !order.hasPhoto) return
        val action = PendingAction(
            id = UUID.randomUUID().toString(), owner = owner, orderId = order.id, orderNumber = order.number,
            status = status, version = order.version, reason = reason, photo = photo,
        )
        commit { old ->
            old.copy(
                actions = old.actions + action,
                // The photo now belongs to the action. A photo of an order that failed is not needed.
                drafts = if (status.isFinal) old.drafts.without(owner, order.id) else old.drafts,
                rejections = old.rejections.filterNot { it.owner == owner && it.orderId == order.id },
            )
        }
        sync()
    }

    /** Throws [IOException] if the photo cannot be saved on the phone. */
    fun addPhoto(data: ByteArray, orderId: String) {
        val owner = owner ?: return
        val file = store.savePhoto(data)
        try {
            commit { it.copy(drafts = it.drafts.without(owner, orderId) + PhotoDraft(owner, orderId, file)) }
        } catch (e: IOException) {
            store.deletePhoto(file)
            throw e
        }
    }

    fun dismissRejection(orderId: String) {
        val owner = owner
        update { old ->
            old.copy(rejections = old.rejections.filterNot { it.owner == owner && it.orderId == orderId })
        }
    }

    // Loading

    suspend fun orders(): List<Order> {
        val start = revision
        return session.orders().also { loaded(it, start) }
    }

    suspend fun order(id: String): Order {
        val start = revision
        return session.order(id).also { loaded(listOf(it), start) }
    }

    private fun loaded(orders: List<Order>, start: Int) {
        // An answer that came during the load is newer than the loaded orders.
        if (start == revision) answers = answers - orders.map { it.id }.toSet()
        val owner = owner
        val closed = orders.filter { it.status.isFinal }.map { it.id }.toSet()
        if (state.drafts.any { it.owner == owner && it.orderId in closed }) {
            update { old ->
                old.copy(drafts = old.drafts.filterNot { it.owner == owner && it.orderId in closed })
            }
        }
    }

    // Sending

    /** Sends the queue now. Called after an action, on start, on return to the app and when the network is back. */
    fun sync() {
        if (isSending || actions.isEmpty()) return
        retry?.cancel()
        isSending = true
        scope.launch {
            try {
                sendAll()
            } finally {
                isSending = false
            }
        }
    }

    private suspend fun sendAll() {
        // An order the server fails on must not hold up the others.
        val skipped = mutableSetOf<String>()
        while (true) {
            val action = actions.firstOrNull { it.orderId !in skipped } ?: break
            try {
                val order = send(action)
                answers = answers + (order.id to order)
                update { old -> old.copy(actions = old.actions.filterNot { it.id == action.id }) }
                revision++
                failures = 0
                lastError = null
            } catch (e: ApiError) {
                if (e.endsSession) return
                if (!e.isTemporary) {
                    reject(action, e)
                    continue
                }
                lastError = e
                if (e !is ApiError.Server) break
                skipped += action.orderId
            } catch (_: SignedOutException) {
                // The queue waits for this courier to come back.
                return
            } catch (e: IOException) {
                log("cannot read the photo", e)
                finish(action, null, "Фото не сохранилось. Снимите его заново")
            }
        }
        if (actions.isNotEmpty()) scheduleRetry()
    }

    private suspend fun send(action: PendingAction): Order {
        if (action.photo != null && !action.photoSent) {
            session.uploadPhoto(store.photo(action.photo), action.orderId)
            update { old ->
                old.copy(actions = old.actions.map { if (it.id == action.id) it.copy(photoSent = true) else it })
            }
        }
        return session.changeStatus(action)
    }

    private suspend fun reject(action: PendingAction, error: ApiError) {
        val order = if (error is ApiError.Conflict) error.order else latest(action.orderId)
        val why = when {
            order?.status == OrderStatus.Cancelled -> "Диспетчер отменил заказ"
            order?.status?.isFinal == true -> "Заказ уже закрыт: ${order.status.title}"
            else -> error.text
        }
        finish(action, order, "$why. «${action.status.title}» не отправлено")
    }

    private suspend fun latest(orderId: String): Order? = try {
        session.order(orderId)
    } catch (_: ApiError) {
        null
    } catch (_: SignedOutException) {
        null
    }

    /** Drops a refused action with the later ones for the same order: they were built on it. */
    private fun finish(action: PendingAction, order: Order?, message: String) {
        val dropped = state.actions.filter { it.owner == action.owner && it.orderId == action.orderId }
        // The order is still open, so the courier will need the photo again.
        val photo = dropped.mapNotNull { it.photo }.lastOrNull()
            ?.takeIf { order?.status?.isFinal != true && photo(it) != null }
        update { old ->
            old.copy(
                actions = old.actions - dropped.toSet(),
                drafts = if (photo == null) old.drafts else old.drafts + PhotoDraft(action.owner, action.orderId, photo),
                rejections = old.rejections.filterNot { it.owner == action.owner && it.orderId == action.orderId } +
                    Rejection(action.owner, action.orderId, action.orderNumber, message),
            )
        }
        if (order != null) answers = answers + (order.id to order)
        revision++
    }

    private fun scheduleRetry() {
        failures++
        retry?.cancel()
        retry = scope.launch {
            delay(retryDelay(failures))
            // sync() cancels the waiting retry, and this one is no longer waiting.
            retry = null
            sync()
        }
    }

    // Storage

    private val owner: String? get() = session.session?.let { "${it.courier.id}@${it.baseUrl}" }

    private fun List<PhotoDraft>.without(owner: String, orderId: String) =
        filterNot { it.owner == owner && it.orderId == orderId }

    /** Saves first: the screen must not show an action that a restart would lose. */
    private fun commit(change: (OutboxState) -> OutboxState) {
        val old = state
        val new = change(old)
        store.save(new)
        state = new
        (old.photos - new.photos).forEach(store::deletePhoto)
    }

    /** After an answer the queue moves on even if the disk fails: a repeat is safe thanks to the key. */
    private fun update(change: (OutboxState) -> OutboxState) {
        try {
            commit(change)
        } catch (e: IOException) {
            log("cannot save the queue", e)
            state = change(state)
        }
    }
}
