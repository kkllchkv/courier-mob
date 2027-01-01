package com.kkllchkv.courier.outbox

import com.kkllchkv.courier.writeAtomically
import java.io.File
import java.util.UUID
import kotlinx.serialization.json.Json

/** Files of the queue: one JSON and the photos next to it. */
class OutboxStore(val folder: File) {
    private val stateFile = File(folder, "state.json")
    private val json = Json {
        encodeDefaults = true
        ignoreUnknownKeys = true
    }

    /** A broken file is set aside, not overwritten: it may be the only trace of a delivery. */
    fun load(): OutboxState {
        if (!stateFile.exists()) return OutboxState()
        val text = stateFile.readText()
        try {
            return json.decodeFromString(text)
        } catch (e: IllegalArgumentException) {
            stateFile.renameTo(File(folder, "broken-${UUID.randomUUID()}.json"))
            throw e
        }
    }

    fun save(state: OutboxState) = stateFile.writeAtomically(json.encodeToString(state).encodeToByteArray())

    fun savePhoto(data: ByteArray): String {
        val name = "${UUID.randomUUID()}.jpg"
        File(folder, name).writeAtomically(data)
        return name
    }

    fun photo(name: String): ByteArray = File(folder, name).readBytes()

    fun deletePhoto(name: String) {
        File(folder, name).delete()
    }
}
