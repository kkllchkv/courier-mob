package com.kkllchkv.courier.screens

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import com.kkllchkv.courier.AppModel
import com.kkllchkv.courier.R
import com.kkllchkv.courier.api.Order
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.time.Instant
import kotlin.time.toJavaInstant

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun OrderScreen(model: AppModel, id: String, close: () -> Unit) {
    val outbox = model.outbox
    val loader = remember(id) { Loader { outbox.order(id) } }
    var actionError by rememberSaveable(id) { mutableStateOf<String?>(null) }
    // Here and not next to the buttons: the answer of the camera may come before the order is loaded.
    val photo = rememberPhotoSource(model, id) { actionError = it }
    LaunchedEffect(id, outbox.revision) { loader.load() }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(loader.value?.number ?: "Заказ") },
                navigationIcon = {
                    IconButton(close, Modifier.testTag(Ids.Order.BACK)) {
                        Icon(painterResource(R.drawable.ic_back), contentDescription = "Назад")
                    }
                },
            )
        },
    ) { padding ->
        RefreshableList(loader, Ids.Order.LIST, rememberLazyListState(), Modifier.padding(padding)) {
            if (loader.error != null) {
                item(key = "error") { LoadError(loader, Ids.Order.ERROR, Ids.Order.RETRY) }
            }
            val order = loader.value?.let(outbox::current)
            if (order != null) {
                outbox.rejection(id)?.let { item(key = "rejection") { RejectionCard(it, outbox) } }
                if (outbox.hasActions(id) || actionError != null || order.status.next.isNotEmpty()) {
                    item(key = "actions") { OrderActions(order, outbox, photo, actionError) { actionError = it } }
                }
                item(key = "state") { State(order) }
                item(key = "delivery") { Delivery(order) }
                item(key = "service") { Service(order) }
            } else if (loader.error == null) {
                item(key = "loading") { Progress("Загружаем заказ…", Ids.Order.LOADING) }
            }
        }
    }
}

@Composable
private fun State(order: Order) = Section {
    Field("Номер", order.number, Ids.Order.NUMBER)
    Field("Статус", order.status.title, Ids.Order.STATUS)
    order.failureReason?.let { Field("Причина", it, Ids.Order.FAILURE_REASON) }
    Field("Фото", if (order.hasPhoto) "Есть" else "Нет", Ids.Order.PHOTO)
}

@Composable
private fun Delivery(order: Order) = Section("Доставка") {
    Field("Клиент", order.customer, Ids.Order.CUSTOMER)
    Field("Телефон", order.phone, Ids.Order.PHONE)
    Field("Адрес", order.address, Ids.Order.ADDRESS)
    Field("Координаты", "${order.lat}, ${order.lon}", Ids.Order.COORDINATES)
    Field("Комментарий", order.comment.ifEmpty { "Нет" }, Ids.Order.COMMENT)
}

@Composable
private fun Service(order: Order) = Section("Служебное") {
    Field("ID", order.id, Ids.Order.ID)
    Field("Версия", order.version.toString(), Ids.Order.VERSION)
    Field("Создан", order.createdAt.local(), Ids.Order.CREATED_AT)
    Field("Изменён", order.updatedAt.local(), Ids.Order.UPDATED_AT)
}

private fun Instant.local(): String =
    DateTimeFormatter.ofLocalizedDateTime(FormatStyle.SHORT, FormatStyle.MEDIUM)
        .format(toJavaInstant().atZone(ZoneId.systemDefault()))

/** A caption with a value. The identifier belongs to the value. */
@Composable
private fun Field(title: String, text: String, id: String) {
    Column {
        Text(
            title,
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(text, Modifier.testTag(id))
    }
}
