package com.kkllchkv.courier.screens

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.kkllchkv.courier.api.Order
import com.kkllchkv.courier.api.OrderStatus
import com.kkllchkv.courier.outbox.Outbox
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/** What the courier can do with the order now. */
@Composable
fun OrderActions(order: Order, outbox: Outbox, photo: PhotoSource, error: String?, onError: (String?) -> Unit) {
    var isPaused by remember { mutableStateOf(false) }
    var presses by remember { mutableIntStateOf(0) }
    var isFailing by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(presses) {
        if (presses == 0) return@LaunchedEffect
        delay(1000)
        isPaused = false
    }

    fun perform(status: OrderStatus, reason: String? = null) {
        try {
            outbox.perform(status, order, reason)
            onError(null)
        } catch (_: IOException) {
            onError("Не удалось сохранить действие на телефоне. Проверьте свободное место")
        }
        // The next button takes the same place: a double tap must not press it too.
        isPaused = true
        presses++
    }

    Section("Действия") {
        if (outbox.hasActions(order.id)) Text("Ждёт отправки", Modifier.testTag(Ids.Order.PENDING))
        if (error != null) ErrorText(error, Ids.Order.ACTION_ERROR)
        when (order.status) {
            OrderStatus.Assigned ->
                MainButton("Принять заказ", Ids.Order.ACCEPT, !isPaused) { perform(OrderStatus.Accepted) }

            OrderStatus.Accepted ->
                MainButton("Забрал заказ", Ids.Order.PICK_UP, !isPaused) { perform(OrderStatus.PickedUp) }

            OrderStatus.PickedUp -> {
                val draft = outbox.draft(order.id)
                if (draft != null) PhotoDraftImage(draft, outbox)
                PhotoButtons(photo, enabled = !isPaused)
                val canDeliver = !isPaused && (draft != null || order.hasPhoto)
                MainButton("Доставлен", Ids.Order.DELIVER, canDeliver) { perform(OrderStatus.Delivered) }
                SecondButton("Не доставлен", Ids.Order.FAIL, !isPaused) { isFailing = true }
            }

            OrderStatus.Delivered, OrderStatus.Failed, OrderStatus.Cancelled, OrderStatus.Unknown -> Unit
        }
    }
    if (isFailing && order.status == OrderStatus.PickedUp) {
        FailureDialog(
            submit = {
                isFailing = false
                perform(OrderStatus.Failed, it)
            },
            close = { isFailing = false },
        )
    }
}

@Composable
private fun PhotoDraftImage(file: String, outbox: Outbox) {
    val image by produceState<ImageBitmap?>(null, file) {
        value = withContext(Dispatchers.IO) {
            outbox.photo(file)?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }?.asImageBitmap()
        }
    }
    image?.let {
        Image(
            bitmap = it,
            contentDescription = "Фото доставки",
            modifier = Modifier.fillMaxWidth().heightIn(max = 200.dp).testTag(Ids.Order.PHOTO_DRAFT),
        )
    }
}

private val suggestions = listOf("Клиент не отвечает", "Неверный адрес", "Клиент отказался")

@Composable
private fun FailureDialog(submit: (String) -> Unit, close: () -> Unit) {
    var reason by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = close,
        modifier = Modifier.idsForTests(),
        title = { Text("Не доставлен") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                OutlinedTextField(
                    value = reason,
                    onValueChange = { reason = it },
                    modifier = Modifier.fillMaxWidth().testTag(Ids.Failure.REASON),
                    label = { Text("Что случилось") },
                )
                suggestions.forEachIndexed { index, text ->
                    TextButton({ reason = text }, Modifier.testTag(Ids.Failure.suggestion(index + 1))) { Text(text) }
                }
            }
        },
        confirmButton = {
            TextButton(
                onClick = { submit(reason.trim()) },
                modifier = Modifier.testTag(Ids.Failure.SUBMIT),
                enabled = reason.isNotBlank(),
            ) { Text("Отправить") }
        },
        dismissButton = {
            TextButton(close, Modifier.testTag(Ids.Failure.CANCEL)) { Text("Отмена") }
        },
    )
}
