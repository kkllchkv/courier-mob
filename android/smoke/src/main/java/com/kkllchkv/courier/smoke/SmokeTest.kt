package com.kkllchkv.courier.smoke

import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.regex.Pattern
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TestWatcher
import org.junit.runner.Description
import org.junit.runner.RunWith

/** Passes through the app against a real backend started with -test-api on the computer. */
@RunWith(AndroidJUnit4::class)
class SmokeTest {
    private val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
    private val output = File(
        InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
            ?: InstrumentationRegistry.getInstrumentation().context.getExternalFilesDir(null)!!.path,
    )

    @get:Rule
    val onFailure = object : TestWatcher() {
        override fun failed(e: Throwable, description: Description) = snapshot("failed-${description.methodName}")
    }

    @Before
    fun setUp() {
        control("reset")
        shell("pm clear $APP")
    }

    @Test
    fun loginListAndOrder() {
        start("--ez resetSession true")
        find("login.login").text = "anna"
        assertFalse("empty password", find("login.submit").isEnabled)
        find("login.password").text = "wrong"
        snapshot("1-login")
        tap("login.submit")
        find("login.error")
        snapshot("2-login-error")
        find("login.password").text = "courier-1"
        tap("login.submit")
        find("orders.row.o-1")
        find("orders.row.o-2")
        assertFalse("another courier's order is visible", device.hasObject(By.res("orders.row.o-3")))
        snapshot("3-orders")

        // A failed refresh keeps the list, "retry" brings the new status.
        control("orders/o-2/cancel")
        control("faults", """{"status":503,"count":1}""")
        find("orders.list").swipe(Direction.DOWN, 0.8f, 1500)
        find("orders.error")
        find("orders.row.o-1")
        snapshot("4-refresh-error")
        tap("orders.retry")
        gone("orders.error")
        assertTrue(find("orders.row.o-2").contentDescription.contains("Отменён"))

        // The session survives a restart.
        stop()
        start()
        tap("orders.row.o-1")
        assertEquals("Мария", find("order.customer").text)
        snapshot("5-order")
        tap("order.back")
        tap("orders.logout")
        find("login.submit")
    }

    /** The server fails, the app is killed, and the actions still arrive. */
    @Test
    fun deliveryThroughTheQueue() {
        logIn("--ez fakeCamera true")
        tap("orders.row.o-1")
        find("order.accept")
        control("faults", """{"status":503,"count":1000}""")
        tap("order.accept")
        find("order.pending")
        tap("order.pickUp")
        find("order.camera")
        assertFalse("delivered without a photo", scrollTo("order.deliver").isEnabled)
        tap("order.camera")
        find("order.photoDraft")
        snapshot("6-photo")
        scrollTo("order.deliver")
        tap("order.deliver")
        gone("order.deliver")
        snapshot("7-delivered-offline")

        stop()
        start()
        assertEquals("Ждут отправки: 3", find("orders.queue").text)
        snapshot("8-queue-after-restart")
        tap("orders.logout")
        find("orders.logoutConfirm")
        snapshot("9-logout-question")
        tap("orders.logoutCancel")

        // One last fault, so that the retry sends the rest.
        control("faults", """{"status":503,"count":1}""")
        gone("orders.queue", LONG)
        val row = find("orders.row.o-1").contentDescription
        assertTrue(row, row.contains("Доставлен") && !row.contains("Ждёт"))
        tap("orders.row.o-1")
        assertEquals("4", scrollTo("order.version").text)
        snapshot("10-delivered")
    }

    /** The dispatcher cancels an order while the courier's action waits: 409. */
    @Test
    fun conflictIsExplained() {
        logIn()
        tap("orders.row.o-1")
        find("order.accept")
        control("faults", """{"status":503,"count":1000}""")
        tap("order.accept")
        find("order.pending")
        control("orders/o-1/cancel")
        control("faults", """{"status":503,"count":1}""")
        val message = find("rejection.message.o-1", LONG).text
        assertEquals("Диспетчер отменил заказ. «Принят» не отправлено", message)
        assertEquals("Отменён", find("order.status").text)
        snapshot("11-conflict")
        tap("rejection.dismiss.o-1")
        gone("rejection.message.o-1")
        gone("order.pending")
    }

    @Test
    fun failedDeliveryNeedsAReason() {
        logIn()
        tap("orders.row.o-2")
        tap("order.accept")
        tap("order.pickUp")
        scrollTo("order.fail")
        tap("order.fail")
        find("failure.reason")
        assertFalse("no reason", find("failure.submit").isEnabled)
        tap("failure.suggestion.2")
        snapshot("12-failure")
        tap("failure.submit")
        assertEquals("Неверный адрес", scrollTo("order.failureReason").text)
        gone("order.pending")
        assertEquals("Не доставлен", find("order.status").text)
    }

    /** First "no", then "yes" in the settings. */
    @Test
    fun cameraPermissionAndRealCamera() {
        logIn()
        tap("orders.row.o-1")
        tap("order.accept")
        tap("order.pickUp")
        tap("order.camera")
        wait(By.res(Pattern.compile(".*:id/permission_deny_button"))).click()
        find("order.cameraDenied")
        find("order.openSettings")
        snapshot("13-camera-denied")
        shell("pm grant $APP android.permission.CAMERA")
        tap("order.camera")
        assertTrue("the camera did not open", device.wait(Until.gone(By.pkg(APP)), TIMEOUT))
        device.waitForIdle()
        snapshot("14-system-camera")
        device.pressBack()
        find("order.camera")
        gone("order.cameraDenied")

        tap("order.camera")
        wait(By.res("com.android.camera2:id/shutter_button").enabled(true)).click()
        wait(By.res("com.android.camera2:id/done_button")).click()
        find("order.photoDraft")
        snapshot("15-real-photo")
        scrollTo("order.deliver")
        tap("order.deliver")
        gone("order.pending")
        assertEquals("Доставлен", scrollTo("order.status").text)
    }

    private fun logIn(extras: String = "") {
        start(extras)
        find("login.login").text = "anna"
        find("login.password").text = "courier-1"
        tap("login.submit")
        find("orders.row.o-1")
    }

    private fun start(extras: String = "") {
        shell("am start -W -n $APP/.MainActivity $extras")
    }

    private fun stop() {
        shell("am force-stop $APP")
    }

    private fun wait(selector: BySelector, timeout: Long = TIMEOUT): UiObject2 =
        device.wait(Until.findObject(selector), timeout) ?: throw AssertionError("not on the screen: $selector")

    private fun find(id: String, timeout: Long = TIMEOUT) = wait(By.res(id), timeout)

    private fun gone(id: String, timeout: Long = TIMEOUT) =
        assertTrue("still on the screen: $id", device.wait(Until.gone(By.res(id)), timeout))

    /** Waits for the button to be enabled: buttons rest for a second after each action. */
    private fun tap(id: String) = wait(By.res(id).enabled(true)).click()

    private fun scrollTo(id: String): UiObject2 {
        find("order.list")
        repeat(6) {
            device.findObject(By.res(id))?.let { return it }
            find("order.list").scroll(Direction.DOWN, 0.5f)
        }
        return find(id)
    }

    /** A screenshot and what Appium would see. */
    private fun snapshot(name: String) {
        output.mkdirs()
        device.waitForIdle()
        device.takeScreenshot(File(output, "$name.png"))
        device.dumpWindowHierarchy(File(output, "$name.xml"))
    }

    private fun shell(command: String) {
        val answer = InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand(command)
        ParcelFileDescriptor.AutoCloseInputStream(answer).use { it.readBytes() }
    }

    /** Calls a /test route of the backend. */
    private fun control(path: String, body: String = "") {
        val connection = URL("$SERVER/test/$path").openConnection() as HttpURLConnection
        connection.requestMethod = "POST"
        connection.doOutput = true
        connection.outputStream.use { it.write(body.encodeToByteArray()) }
        assertTrue(path, connection.responseCode in 200..299)
        connection.disconnect()
    }

    private companion object {
        const val APP = "com.kkllchkv.courier"
        const val SERVER = "http://10.0.2.2:8080"
        const val TIMEOUT = 20_000L

        /** Enough for the growing pauses between retries. */
        const val LONG = 90_000L
    }
}
