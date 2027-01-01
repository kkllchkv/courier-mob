package com.kkllchkv.courier

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.LifecycleStartEffect
import com.kkllchkv.courier.screens.HomeScreen
import com.kkllchkv.courier.screens.LoginScreen
import com.kkllchkv.courier.screens.idsForTests

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val fromRecents = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        val config = AppConfig.from(intent, isFresh = savedInstanceState == null && !fromRecents)
        val model = (application as CourierApplication).model(config)
        setContent { CourierApp(model) }
    }
}

@Composable
private fun CourierApp(model: AppModel) {
    MaterialTheme(if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
        Surface(Modifier.fillMaxSize().idsForTests()) {
            val session = model.session.session
            if (session == null) {
                LoginScreen(model.session)
            } else {
                // New screens per session, so one courier never sees another's.
                key(session.token) { HomeScreen(model) }
            }
        }
    }
    LifecycleStartEffect(model) {
        model.outbox.sync()
        onStopOrDispose {}
    }
}
