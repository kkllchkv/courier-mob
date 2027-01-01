package com.kkllchkv.courier.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.kkllchkv.courier.BuildConfig
import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.session.SessionModel
import kotlinx.coroutines.launch

@Composable
fun LoginScreen(session: SessionModel) {
    var login by rememberSaveable { mutableStateOf("") }
    // Not saveable: Android would write the password to disk.
    var password by remember { mutableStateOf("") }
    var error by rememberSaveable { mutableStateOf<String?>(null) }
    var isSubmitting by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val canSubmit = login.isNotEmpty() && password.isNotEmpty() && !isSubmitting

    fun submit() {
        if (!canSubmit) return
        isSubmitting = true
        error = null
        focus.clearFocus()
        scope.launch {
            try {
                session.logIn(login, password)
            } catch (e: ApiError) {
                error = e.text
            } finally {
                isSubmitting = false
            }
        }
    }

    Column(
        Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Text(
            "Курьер",
            Modifier.testTag(Ids.Login.TITLE).semantics { heading() },
            style = MaterialTheme.typography.headlineLarge,
        )
        session.notice?.let { Text(it, Modifier.testTag(Ids.Login.NOTICE)) }
        OutlinedTextField(
            value = login,
            onValueChange = { login = it },
            modifier = Modifier.fillMaxWidth().testTag(Ids.Login.LOGIN),
            enabled = !isSubmitting,
            label = { Text("Логин") },
            singleLine = true,
            keyboardOptions = KeyboardOptions(
                capitalization = KeyboardCapitalization.None,
                autoCorrectEnabled = false,
                imeAction = ImeAction.Next,
            ),
        )
        OutlinedTextField(
            value = password,
            onValueChange = { password = it },
            modifier = Modifier.fillMaxWidth().testTag(Ids.Login.PASSWORD),
            enabled = !isSubmitting,
            label = { Text("Пароль") },
            singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go),
            keyboardActions = KeyboardActions(onGo = { submit() }),
        )
        error?.let { ErrorText(it, Ids.Login.ERROR) }
        if (isSubmitting) {
            Progress("Входим…", Ids.Login.PROGRESS)
        } else {
            MainButton("Войти", Ids.Login.SUBMIT, enabled = canSubmit, onClick = ::submit)
        }
        Column {
            val style = MaterialTheme.typography.bodySmall
            Text("Сервер: ${session.api.baseUrl}", Modifier.testTag(Ids.Login.SERVER), style = style)
            Text(
                "Версия ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                Modifier.testTag(Ids.Login.VERSION),
                style = style,
            )
        }
    }
}
