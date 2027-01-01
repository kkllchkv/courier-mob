package com.kkllchkv.courier.session

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.kkllchkv.courier.writeAtomically
import java.io.File
import java.io.IOException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.serialization.json.Json

/** The session in an encrypted file. The key lives in Android Keystore and cannot be copied from the phone. */
class KeystoreSessionStore(private val file: File) : SessionStore {
    override fun load(): Session? {
        if (!file.exists()) return null
        val bytes = file.readBytes()
        if (bytes.size <= IV_SIZE) throw IOException("the session file is cut")
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, IV_SIZE))
        return Json.decodeFromString(cipher.doFinal(bytes, IV_SIZE, bytes.size - IV_SIZE).decodeToString())
    }

    override fun save(session: Session) {
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        file.writeAtomically(cipher.iv + cipher.doFinal(Json.encodeToString(session).encodeToByteArray()))
    }

    override fun clear() {
        if (file.exists() && !file.delete()) throw IOException("cannot delete the session file")
    }

    private fun key(): SecretKey {
        val keys = KeyStore.getInstance(PROVIDER).apply { load(null) }
        (keys.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val spec = KeyGenParameterSpec.Builder(ALIAS, purposes)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER).apply { init(spec) }.generateKey()
    }

    private companion object {
        const val PROVIDER = "AndroidKeyStore"
        const val ALIAS = "session"
        const val CIPHER = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
    }
}
