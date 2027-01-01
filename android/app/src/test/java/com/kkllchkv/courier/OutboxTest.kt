package com.kkllchkv.courier

import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.api.Courier
import com.kkllchkv.courier.api.OrderStatus
import com.kkllchkv.courier.outbox.Outbox
import com.kkllchkv.courier.outbox.OutboxState
import com.kkllchkv.courier.outbox.OutboxStore
import com.kkllchkv.courier.session.Session
import com.kkllchkv.courier.session.SessionModel
import java.io.File
import java.io.IOException
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

@OptIn(ExperimentalCoroutinesApi::class)
class OutboxTest {
    @get:Rule
    val temporary = TemporaryFolder()
    private val store by lazy { OutboxStore(File(temporary.root, "outbox")) }
    private val jpeg = "jpeg".encodeToByteArray()
    private val offline = Fail(ApiError.Offline)

    private fun TestScope.outbox(script: Script, session: Session = anna) =
        Outbox(SessionModel(script.client, MemoryStore(session)), store, backgroundScope)

    private fun accepted() = Reply(200, orderBody(status = "accepted", version = 2))

    @Test
    fun actionIsSentAndLeavesTheQueue() = runTest {
        val script = Script(accepted())
        val outbox = outbox(script)
        outbox.perform(OrderStatus.Accepted, order())
        assertEquals("the screen must not wait for the server", OrderStatus.Accepted, outbox.current(order()).status)
        runCurrent()
        assertTrue(outbox.actions.isEmpty() && outbox.lastError == null && outbox.revision == 1)
        assertEquals(2, outbox.current(order()).version)
        assertEquals("""{"status":"accepted","version":1}""", script.requests[0].body!!.decodeToString())
    }

    @Test
    fun actionSurvivesARestartWithTheSameKey() = runTest {
        val before = Script(offline)
        val first = outbox(before)
        first.perform(OrderStatus.Accepted, order())
        runCurrent()
        assertEquals(ApiError.Offline, first.lastError)

        val after = Script(accepted())
        val second = outbox(after)
        assertTrue(second.hasActions("o-1"))
        second.sync()
        runCurrent()
        assertTrue(second.actions.isEmpty())
        assertNotNull(before.keys[0])
        assertEquals(before.keys[0], after.keys[0])
        assertArrayEquals(before.requests[0].body, after.requests[0].body)
    }

    @Test
    fun retriesByItselfWithGrowingPausesAndTheSameKey() = runTest {
        val script = Script(Reply(503, errorBody("injected_fault")), Fail(ApiError.Timeout), accepted())
        val outbox = outbox(script)
        outbox.perform(OrderStatus.Accepted, order())
        runCurrent()
        assertEquals(1, script.requests.size)
        advanceTimeBy(2.seconds)
        runCurrent()
        assertEquals(2, script.requests.size)
        advanceTimeBy(3.seconds)
        assertEquals("the second pause is 4 seconds", 2, script.requests.size)
        advanceTimeBy(1.seconds)
        runCurrent()
        assertEquals(3, script.requests.size)
        assertEquals(1, script.keys.toSet().size)
        assertTrue(outbox.actions.isEmpty())
    }

    @Test
    fun wholeDeliveryWithoutConnection() = runTest {
        val script = Script(offline)
        val outbox = outbox(script)
        outbox.perform(OrderStatus.Accepted, order())
        outbox.perform(OrderStatus.PickedUp, order())
        outbox.perform(OrderStatus.Delivered, order())
        assertEquals("delivered without a photo", 2, outbox.actions.size)
        outbox.addPhoto(jpeg, "o-1")
        outbox.perform(OrderStatus.Delivered, order())
        assertEquals(listOf(1, 2, 3), outbox.actions.map { it.version })
        assertEquals(OrderStatus.Delivered, outbox.current(order()).status)
        assertNull(outbox.draft("o-1"))
        runCurrent()

        script.then(
            accepted(), Reply(200, orderBody(status = "picked_up", version = 3)),
            Reply(200, orderBody(status = "picked_up", version = 3)),
            Reply(200, orderBody(status = "delivered", version = 4)),
        )
        outbox.sync()
        runCurrent()
        assertEquals(listOf("POST status", "POST status", "PUT photo", "POST status"), script.calls.takeLast(4))
        assertTrue(outbox.actions.isEmpty())
        assertEquals("the photo is left on the phone", listOf("state.json"), store.folder.list()!!.toList())
    }

    @Test
    fun doubleTapIsOneAction() = runTest {
        val outbox = outbox(Script(offline))
        outbox.perform(OrderStatus.Accepted, order())
        outbox.perform(OrderStatus.Accepted, order())
        assertEquals(1, outbox.actions.size)
    }

    @Test
    fun photoIsNotUploadedTwice() = runTest {
        val script = Script(Reply(200, orderBody(status = "picked_up", version = 3)), Fail(ApiError.Timeout))
        val outbox = outbox(script)
        outbox.addPhoto(jpeg, "o-1")
        outbox.perform(OrderStatus.Delivered, order("picked_up", 3))
        runCurrent()
        script.then(Reply(200, orderBody(status = "delivered", version = 4)))
        outbox.sync()
        runCurrent()
        assertEquals(listOf("PUT photo", "POST status", "POST status"), script.calls)
    }

    @Test
    fun cancelledOrderDropsItsActionsAndTellsTheCourier() = runTest {
        val script = Script(offline)
        val first = outbox(script)
        first.perform(OrderStatus.Accepted, order())
        first.perform(OrderStatus.PickedUp, order())
        runCurrent()
        script.then(Reply(409, conflictBody(orderBody(status = "cancelled", version = 2))))
        first.sync()
        runCurrent()
        assertEquals("a refused action was repeated", 2, script.requests.size)
        assertEquals(OrderStatus.Cancelled, first.current(order()).status)

        val restarted = outbox(script)
        assertTrue(restarted.actions.isEmpty())
        assertEquals("Диспетчер отменил заказ. «Принят» не отправлено", restarted.rejection("o-1")?.message)
        restarted.dismissRejection("o-1")
        assertTrue(outbox(script).rejections.isEmpty())
    }

    @Test
    fun refusedDeliveryKeepsThePhoto() = runTest {
        val script = Script(
            Reply(200, orderBody(status = "picked_up", version = 3)),
            Reply(409, conflictBody(orderBody(status = "picked_up", version = 5))),
        )
        val outbox = outbox(script)
        outbox.addPhoto(jpeg, "o-1")
        outbox.perform(OrderStatus.Delivered, order("picked_up", 3))
        runCurrent()
        assertArrayEquals(jpeg, outbox.photo(outbox.draft("o-1")!!))
        assertNotNull(outbox.rejection("o-1"))
    }

    @Test
    fun expiredSessionKeepsTheQueue() = runTest {
        val outbox = outbox(Script(Reply(401, errorBody("token_expired"))))
        outbox.perform(OrderStatus.Accepted, order())
        runCurrent()
        assertTrue("nobody is signed in", outbox.actions.isEmpty())
        assertEquals(1, outbox.state.actions.size)
    }

    @Test
    fun anotherCourierDoesNotSeeTheQueue() = runTest {
        val first = outbox(Script(offline))
        first.addPhoto(jpeg, "o-2")
        first.perform(OrderStatus.Accepted, order())
        runCurrent()

        val script = Script(offline)
        val second = outbox(script, Session("t-2", Courier("c-2", "Борис"), SERVER))
        second.sync()
        runCurrent()
        assertTrue(second.actions.isEmpty() && second.draft("o-2") == null && script.requests.isEmpty())
        assertEquals(1, outbox(script).actions.size)
    }

    @Test
    fun oneFailingOrderDoesNotHoldUpOthers() = runTest {
        val outbox = outbox(
            Script(
                Reply(503, errorBody("injected_fault")),
                Reply(200, orderBody(id = "o-2", status = "accepted", version = 2)),
            ),
        )
        outbox.perform(OrderStatus.Accepted, order())
        outbox.perform(OrderStatus.Accepted, order(id = "o-2"))
        runCurrent()
        assertEquals(listOf("o-1"), outbox.actions.map { it.orderId })
    }

    @Test
    fun appliedActionIsNotCountedTwice() = runTest {
        val outbox = outbox(Script(Fail(ApiError.Timeout)))
        outbox.perform(OrderStatus.Accepted, order())
        runCurrent()
        // The server did it, only the answer got lost. The list already has the new version.
        assertEquals(2, outbox.current(order("accepted", 2)).version)
    }

    @Test
    fun freshListReplacesOldAnswers() = runTest {
        val outbox = outbox(Script(accepted(), Reply(200, """{"orders":[${orderBody()}]}""")))
        outbox.perform(OrderStatus.Accepted, order())
        runCurrent()
        // The training server was restarted and everything is back to version 1.
        assertEquals(OrderStatus.Assigned, outbox.current(outbox.orders()[0]).status)
    }

    @Test
    fun brokenFileIsSetAside() = runTest {
        store.folder.mkdirs()
        File(store.folder, "state.json").writeText("{")
        assertEquals(OutboxState(), outbox(Script(offline)).state)
        assertTrue(store.folder.list()!!.single().startsWith("broken-"))
    }

    @Test
    fun actionThatCannotBeSavedIsNotShown() = runTest {
        // A file where the folder should be.
        store.folder.writeText("")
        val outbox = outbox(Script(offline))
        assertThrows(IOException::class.java) { outbox.perform(OrderStatus.Accepted, order()) }
        assertTrue(outbox.actions.isEmpty())
    }
}
