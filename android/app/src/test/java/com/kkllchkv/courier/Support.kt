package com.kkllchkv.courier

import com.kkllchkv.courier.api.ApiClient
import com.kkllchkv.courier.api.ApiError
import com.kkllchkv.courier.api.Courier
import com.kkllchkv.courier.api.HttpRequest
import com.kkllchkv.courier.api.HttpResponse
import com.kkllchkv.courier.api.Order
import com.kkllchkv.courier.session.Session
import com.kkllchkv.courier.session.SessionStore

const val SERVER = "http://127.0.0.1:8080"

sealed interface Answer
class Reply(val status: Int, val body: String) : Answer
class Fail(val error: ApiError) : Answer

/** Answers in order and remembers the requests. The last answer repeats. */
class Script(vararg first: Answer) {
    private var answers = first.toList()
    val requests = mutableListOf<HttpRequest>()

    /** For example "POST status". */
    val calls get() = requests.map { "${it.method} ${it.url.substringAfterLast('/')}" }
    val keys get() = requests.map { it.headers["Idempotency-Key"] }

    fun then(vararg answers: Answer) {
        this.answers = answers.toList()
    }

    val client = ApiClient(SERVER) { request ->
        requests += request
        val answer = answers.first()
        if (answers.size > 1) answers = answers.drop(1)
        when (answer) {
            is Reply -> HttpResponse(answer.status, answer.body.encodeToByteArray())
            is Fail -> throw answer.error
        }
    }
}

fun errorBody(code: String) = """{"error":{"code":"$code","message":"text"}}"""

fun conflictBody(order: String) = """{"error":{"code":"version_conflict","message":"text"},"order":$order}"""

fun orderBody(
    id: String = "o-1",
    status: String = "assigned",
    version: Int = 1,
    createdAt: String = "2027-01-01T03:39:41.233059Z",
) = """{"id":"$id","number":"K-0001","status":"$status","version":$version,"customer":"Мария",
    "phone":"+70000000001","address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12",
    "has_photo":false,"created_at":"$createdAt","updated_at":"2027-01-01T03:39:41Z"}"""

fun order(status: String = "assigned", version: Int = 1, id: String = "o-1"): Order =
    ApiClient.json.decodeFromString(orderBody(id, status, version))

class MemoryStore(var saved: Session? = null) : SessionStore {
    override fun load() = saved
    override fun save(session: Session) {
        saved = session
    }

    override fun clear() {
        saved = null
    }
}

val anna = Session("t-1", Courier("c-1", "Анна Тестова"), SERVER)
