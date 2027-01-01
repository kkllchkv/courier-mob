import Foundation

/// Startup settings. Tests pass them as launch arguments or environment variables.
struct AppConfig {
    static let defaultBaseURL = URL(string: "http://127.0.0.1:8080")!

    let baseURL: URL
    /// Forget the saved session before the first screen.
    let resetSession: Bool

    /// Order: launch argument `-baseURL`, variable `COURIER_BASE_URL`, build setting, default.
    init(arguments: [String: Any], environment: [String: String], buildValue: String?) {
        let candidates = [arguments["baseURL"] as? String, environment["COURIER_BASE_URL"], buildValue]
        baseURL = candidates.lazy.compactMap(Self.httpURL).first ?? Self.defaultBaseURL
        resetSession = (arguments["resetSession"] as? NSString)?.boolValue ?? false
    }

    static func current() -> AppConfig {
        AppConfig(
            arguments: UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain),
            environment: ProcessInfo.processInfo.environment,
            buildValue: Bundle.main.object(forInfoDictionaryKey: "CourierBaseURL") as? String
        )
    }

    private static func httpURL(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text), ["http", "https"].contains(url.scheme), url.host() != nil
        else { return nil }
        return url
    }
}
