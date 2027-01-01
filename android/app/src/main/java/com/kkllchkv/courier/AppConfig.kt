package com.kkllchkv.courier

import android.content.Intent

/** Startup settings. In a debug build tests pass them as extras of the launch intent. */
class AppConfig(
    val baseUrl: String = BuildConfig.BASE_URL,
    /** Forget the saved session before the first screen. */
    val resetSession: Boolean = false,
    /** "Снять фото" gives a drawn picture instead of opening the camera. */
    val fakeCamera: Boolean = false,
) {
    companion object {
        /** [isFresh] is false when Android brings back an old launch: it must not sign the courier out again. */
        fun from(intent: Intent, isFresh: Boolean): AppConfig {
            // Any app on the phone can send extras, so a release build ignores them.
            if (!BuildConfig.DEBUG) return AppConfig()
            val url = intent.getStringExtra("baseURL")
            return AppConfig(
                baseUrl = if (url != null && isHttpUrl(url)) url else BuildConfig.BASE_URL,
                resetSession = isFresh && intent.flag("resetSession"),
                fakeCamera = intent.flag("fakeCamera"),
            )
        }

        /** Both `--ez name true` and `--es name YES` work. */
        private fun Intent.flag(name: String): Boolean =
            getBooleanExtra(name, false) || getStringExtra(name)?.uppercase() in setOf("YES", "TRUE", "1")

        private fun isHttpUrl(text: String): Boolean = try {
            val uri = java.net.URI(text)
            uri.scheme in setOf("http", "https") && !uri.host.isNullOrEmpty()
        } catch (_: java.net.URISyntaxException) {
            false
        }
    }
}
