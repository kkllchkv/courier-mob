package com.kkllchkv.courier

import android.app.Application
import android.net.ConnectivityManager
import android.net.Network as AndroidNetwork
import android.util.Log
import com.kkllchkv.courier.api.ApiClient
import com.kkllchkv.courier.api.Network
import com.kkllchkv.courier.outbox.Outbox
import com.kkllchkv.courier.outbox.OutboxStore
import com.kkllchkv.courier.session.KeystoreSessionStore
import com.kkllchkv.courier.session.SessionModel
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

class CourierApplication : Application() {
    private var model: AppModel? = null

    /**
     * One model per process: two queues over one file would spoil it.
     * So settings of a later launch work only after the process is stopped.
     */
    fun model(config: AppConfig): AppModel = model ?: AppModel(this, config).also { model = it }
}

/** What lives longer than a screen. */
class AppModel(app: Application, val config: AppConfig) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val connectivity = app.getSystemService(ConnectivityManager::class.java)

    val session = SessionModel(
        api = ApiClient(config.baseUrl, Network(isOnline = { connectivity.activeNetwork != null })),
        store = KeystoreSessionStore(File(app.noBackupFilesDir, "session")),
        reset = config.resetSession,
        log = { text, error -> Log.e("CourierSession", text, error) },
    )
    val outbox = Outbox(
        session = session,
        store = OutboxStore(File(app.noBackupFilesDir, "outbox")),
        scope = scope,
        log = { text, error -> Log.e("CourierOutbox", text, error) },
    )

    init {
        connectivity.registerDefaultNetworkCallback(
            object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: AndroidNetwork) {
                    scope.launch { outbox.sync() }
                }
            },
        )
    }

    fun logOut() {
        scope.launch { session.logOut() }
    }
}
