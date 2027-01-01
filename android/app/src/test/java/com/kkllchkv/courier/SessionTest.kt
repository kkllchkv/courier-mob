package com.kkllchkv.courier

import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.session.SessionModel
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SessionTest {
    private val login = """{"access_token":"t-2","expires_at":"2027-01-01T15:39:41Z","courier":{"id":"c-1","name":"Анна"}}"""

    @Test
    fun loginIsSaved() = runTest {
        val store = MemoryStore()
        val model = SessionModel(Script(Reply(200, login)).client, store)
        model.logIn("anna", "courier-1")
        assertEquals("t-2", model.session?.token)
        assertEquals(model.session, store.saved)
    }

    @Test
    fun expiredTokenEndsTheSessionWithAReason() = runTest {
        val store = MemoryStore(anna)
        val model = SessionModel(Script(Reply(401, errorBody("token_expired"))).client, store)
        val result = runCatching { model.orders() }
        assertTrue(result.exceptionOrNull() is ApiError.Server)
        assertNull(model.session)
        assertNull(store.saved)
        assertEquals("Сессия истекла. Войдите снова", model.notice)
    }

    @Test
    fun signingOutWorksWithoutConnection() = runTest {
        val store = MemoryStore(anna)
        val model = SessionModel(Script(Fail(ApiError.Offline)).client, store)
        model.logOut()
        assertNull(model.session)
        assertNull(store.saved)
    }

    @Test
    fun tokenOfAnotherServerIsForgotten() {
        val store = MemoryStore(anna.copy(baseUrl = "http://other"))
        assertNull(SessionModel(Script(Fail(ApiError.Offline)).client, store).session)
        assertNull(store.saved)
    }

    @Test
    fun tokenDoesNotGetIntoALog() = assertTrue("t-1" !in anna.toString())
}
