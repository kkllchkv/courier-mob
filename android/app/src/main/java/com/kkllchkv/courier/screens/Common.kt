package com.kkllchkv.courier.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.kkllchkv.courier.outbox.Outbox
import com.kkllchkv.courier.outbox.Rejection
import kotlinx.coroutines.launch

/** A list that reloads when the courier pulls it down. */
@Composable
fun RefreshableList(
    loader: Loader<*>,
    tag: String,
    state: LazyListState,
    modifier: Modifier = Modifier,
    content: LazyListScope.() -> Unit,
) {
    val scope = rememberCoroutineScope()
    // Not loader.isLoading: a load in the background must not move the list.
    var isPulled by remember { mutableStateOf(false) }
    PullToRefreshBox(
        isRefreshing = isPulled,
        onRefresh = {
            scope.launch {
                isPulled = true
                loader.load()
                isPulled = false
            }
        },
        modifier = modifier.fillMaxSize(),
    ) {
        LazyColumn(
            modifier = Modifier.fillMaxSize().testTag(tag),
            state = state,
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            content = content,
        )
    }
}

@Composable
fun Section(title: String? = null, content: @Composable () -> Unit) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (title != null) Text(title, style = MaterialTheme.typography.titleSmall)
            content()
        }
    }
}

@Composable
fun MainButton(text: String, id: String, enabled: Boolean = true, onClick: () -> Unit) {
    Button(onClick, Modifier.fillMaxWidth().testTag(id), enabled) { Text(text) }
}

@Composable
fun SecondButton(text: String, id: String, enabled: Boolean = true, onClick: () -> Unit) {
    OutlinedButton(onClick, Modifier.fillMaxWidth().testTag(id), enabled) { Text(text) }
}

@Composable
fun Progress(text: String, id: String) {
    Row(
        Modifier.fillMaxWidth().padding(16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CircularProgressIndicator(Modifier.size(24.dp))
        Text(text, Modifier.testTag(id))
    }
}

@Composable
fun ErrorText(text: String, id: String) {
    Text(text, Modifier.testTag(id), color = MaterialTheme.colorScheme.error)
}

@Composable
fun LoadError(loader: Loader<*>, messageId: String, retryId: String) {
    val error = loader.error ?: return
    val scope = rememberCoroutineScope()
    Section {
        ErrorText(error.text, messageId)
        SecondButton("Повторить", retryId, enabled = !loader.isLoading) { scope.launch { loader.load() } }
    }
}

/** Why an action was refused. Shown until the courier confirms. */
@Composable
fun RejectionCard(rejection: Rejection, outbox: Outbox, showsNumber: Boolean = false) {
    Card(
        Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.errorContainer,
            contentColor = MaterialTheme.colorScheme.onErrorContainer,
        ),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                if (showsNumber) "${rejection.orderNumber}. ${rejection.message}" else rejection.message,
                Modifier.testTag(Ids.Rejection.message(rejection.orderId)),
            )
            MainButton("Понятно", Ids.Rejection.dismiss(rejection.orderId)) {
                outbox.dismissRejection(rejection.orderId)
            }
        }
    }
}
