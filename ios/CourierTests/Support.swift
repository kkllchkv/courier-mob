import Foundation
@testable import Courier

let server = URL(string: "http://127.0.0.1:8080")!

/// A client that gets one fixed answer instead of the network.
func client(_ status: Int, _ body: String) -> APIClient {
    APIClient(baseURL: server) { request in
        (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

func client(failing code: URLError.Code) -> APIClient {
    APIClient(baseURL: server) { _ in throw URLError(code) }
}

func errorBody(_ code: String) -> String {
    #"{"error":{"code":"\#(code)","message":"text"}}"#
}

func orderBody(
    id: String = "o-1", status: String = "assigned", version: Int = 1, createdAt: String = "2027-01-01T03:39:41.233059Z"
) -> String {
    """
    {"id":"\(id)","number":"K-0001","status":"\(status)","version":\(version),"customer":"Мария","phone":"+70000000001",
    "address":"ул. Примерная, 1","lat":55.7558,"lon":37.6173,"comment":"Домофон 12","has_photo":false,
    "created_at":"\(createdAt)","updated_at":"2027-01-01T03:39:41Z"}
    """
}

final class MemoryStore: SessionStore, @unchecked Sendable {
    var saved: Session?
    init(_ saved: Session? = nil) { self.saved = saved }
    func load() -> Session? { saved }
    func save(_ session: Session) { saved = session }
    func clear() { saved = nil }
}

let anna = Session(token: "t-1", courier: Courier(id: "c-1", name: "Анна Тестова"), baseURL: server)
