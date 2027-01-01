package com.kkllchkv.courier

import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.api.OrderStatus
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlinx.coroutines.runBlocking

class ApiClientTest {
    private fun failure(answer: Answer): ApiError =
        assertThrows(ApiError::class.java) { runBlocking { Script(answer).client.orders("t-1") } }

    @Test
    fun readsOrdersAndSendsTheToken() = runTest {
        val script = Script(Reply(200, """{"orders":[${orderBody()}]}"""))
        val order = script.client.orders("t-1").single()
        assertEquals(OrderStatus.Assigned, order.status)
        assertEquals("2027-01-01T03:39:41.233059Z", order.createdAt.toString())
        assertEquals("Bearer t-1", script.requests.single().headers["Authorization"])
        assertEquals("$SERVER/v1/orders", script.requests.single().url)
    }

    @Test
    fun newStatusAndNewFieldDoNotBreakTheList() = runTest {
        val body = orderBody(status = "returned").replaceFirst("{", """{"new_field":1,""")
        val orders = Script(Reply(200, """{"orders":[$body]}""")).client.orders("t-1")
        assertEquals(OrderStatus.Unknown, orders.single().status)
    }

    @Test
    fun errorsAreToldApartByCode() {
        val expired = failure(Reply(401, errorBody("token_expired")))
        assertTrue(expired.endsSession && !expired.isTemporary)
        assertTrue(!failure(Reply(401, errorBody("invalid_credentials"))).endsSession)
        assertTrue(failure(Reply(503, errorBody("injected_fault"))).isTemporary)
        assertTrue(failure(Reply(404, "<html>")).isTemporary)
        assertTrue(!failure(Reply(422, errorBody("photo_required"))).isTemporary)
        assertEquals(ApiError.BadResponse, failure(Reply(200, "<html>")))
        assertEquals(ApiError.BadResponse, failure(Reply(200, """{"orders":[{}]}""")))
    }

    @Test
    fun conflictCarriesTheOrder() {
        val error = failure(Reply(409, conflictBody(orderBody(status = "cancelled", version = 2))))
        assertEquals(OrderStatus.Cancelled, (error as ApiError.Conflict).order.status)
    }
}
