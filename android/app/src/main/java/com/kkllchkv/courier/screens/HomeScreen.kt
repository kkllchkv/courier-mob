package com.kkllchkv.courier.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.unit.dp
import com.kkllchkv.courier.AppModel
import com.kkllchkv.courier.api.Order
import com.kkllchkv.courier.outbox.Outbox

/** The list, and an order over it. The loaded list stays while an order is open. */
@Composable
fun HomeScreen(model: AppModel) {
    val outbox = model.outbox
    val loader = remember { Loader { outbox.orders() } }
    val listState = rememberLazyListState()
    var openOrder by rememberSaveable { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) { outbox.sync() }
    LaunchedEffect(openOrder, outbox.revision) { if (openOrder == null) loader.load() }

    when (val id = openOrder) {
        null -> OrdersScreen(model, loader, listState) { openOrder = it }
        else -> {
            BackHandler { openOrder = null }
            OrderScreen(model, id) { openOrder = null }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun OrdersScreen(
    model: AppModel,
    loader: Loader<List<Order>>,
    listState: LazyListState,
    open: (String) -> Unit,
) {
    val outbox = model.outbox
    var isLeaving by rememberSaveable { mutableStateOf(false) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Заказы") },
                actions = {
                    TextButton(
                        onClick = { if (outbox.actions.isEmpty()) model.logOut() else isLeaving = true },
                        modifier = Modifier.testTag(Ids.Orders.LOGOUT),
                    ) { Text("Выйти") }
                },
            )
        },
    ) { padding ->
        RefreshableList(loader, Ids.Orders.LIST, listState, Modifier.padding(padding)) {
            if (loader.error != null) {
                item(key = "error") { LoadError(loader, Ids.Orders.ERROR, Ids.Orders.RETRY) }
            }
            items(outbox.rejections, key = { "rejection ${it.orderId}" }) {
                RejectionCard(it, outbox, showsNumber = true)
            }
            if (outbox.actions.isNotEmpty()) item(key = "queue") { Queue(outbox) }
            val orders = loader.value
            if (orders == null) {
                if (loader.error == null) item(key = "loading") { Progress("Загружаем заказы…", Ids.Orders.LOADING) }
            } else {
                if (orders.isEmpty()) {
                    item(key = "empty") { Text("Заказов пока нет", Modifier.testTag(Ids.Orders.EMPTY)) }
                }
                items(orders, key = { it.id }) { order ->
                    OrderRow(outbox.current(order), outbox.hasActions(order.id)) { open(order.id) }
                }
            }
        }
    }

    if (isLeaving) {
        AlertDialog(
            onDismissRequest = { isLeaving = false },
            modifier = Modifier.idsForTests(),
            title = { Text("Есть неотправленные действия") },
            text = { Text("Они останутся на телефоне и отправятся, когда вы снова войдёте.") },
            confirmButton = {
                TextButton({ model.logOut() }, Modifier.testTag(Ids.Orders.LOGOUT_CONFIRM)) { Text("Выйти") }
            },
            dismissButton = {
                TextButton({ isLeaving = false }, Modifier.testTag(Ids.Orders.LOGOUT_CANCEL)) { Text("Остаться") }
            },
        )
    }
}

@Composable
private fun Queue(outbox: Outbox) {
    Section {
        Text("Ждут отправки: ${outbox.actions.size}", Modifier.testTag(Ids.Orders.QUEUE))
        SecondButton(
            if (outbox.isSending) "Отправляем…" else "Отправить сейчас",
            Ids.Orders.QUEUE_SEND,
            enabled = !outbox.isSending,
        ) { outbox.sync() }
        outbox.lastError?.let { Text(it.text, style = MaterialTheme.typography.bodySmall) }
    }
}

@Composable
private fun OrderRow(order: Order, isPending: Boolean, open: () -> Unit) {
    val summary = listOfNotNull(
        order.number, order.address, order.status.title, if (isPending) "Ждёт отправки" else null,
    ).joinToString()
    Card(
        onClick = open,
        // One element without children. Otherwise Android moves the description to a child without the identifier.
        modifier = Modifier.fillMaxWidth().clearAndSetSemantics {
            testTag = Ids.Orders.row(order.id)
            contentDescription = summary
            role = Role.Button
            onClick {
                open()
                true
            }
        },
    ) {
        Column(Modifier.padding(16.dp)) {
            Text(order.number, style = MaterialTheme.typography.titleMedium)
            Text(order.address)
            Text(order.status.title, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (isPending) Text("Ждёт отправки", color = MaterialTheme.colorScheme.primary)
        }
    }
}
