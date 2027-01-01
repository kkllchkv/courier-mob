import Foundation
import Testing
@testable import Courier

struct AppConfigTests {
    @Test func argumentBeatsEnvironmentBeatsBuild() {
        let argument = ["baseURL": "http://a:1"], environment = ["COURIER_BASE_URL": "http://b:2"]
        func url(_ arguments: [String: Any], _ environment: [String: String], _ build: String?) -> String {
            AppConfig(arguments: arguments, environment: environment, buildValue: build).baseURL.absoluteString
        }
        #expect(url(argument, environment, "http://c:3") == "http://a:1")
        #expect(url([:], environment, "http://c:3") == "http://b:2")
        #expect(url([:], [:], "http://c:3") == "http://c:3")
        #expect(url(["baseURL": "nonsense"], [:], "") == "http://127.0.0.1:8080")
    }

    @Test func buildSettingReachesTheApp() {
        let value = Bundle.main.object(forInfoDictionaryKey: "CourierBaseURL") as? String
        #expect(value.flatMap(URL.init(string:))?.host() != nil)
    }
}
