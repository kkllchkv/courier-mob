import Foundation
import Security

struct Session: Codable, Equatable, Sendable {
    let token: String
    let courier: Courier
    /// A token is sent only to the server that issued it.
    let baseURL: URL
}

protocol SessionStore: Sendable {
    func load() throws -> Session?
    func save(_ session: Session) throws
    func clear() throws
}

struct KeychainError: Error {
    let status: OSStatus
}

struct KeychainSessionStore: SessionStore {
    var service = "com.kkllchkv.courier.session"

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "current"]
    }

    func load() throws -> Session? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return try JSONDecoder().decode(Session.self, from: data)
    }

    func save(_ session: Session) throws {
        try clear()
        let item = query.merging([
            kSecValueData: try JSONEncoder().encode(session),
            // Readable in the background after the first unlock, never copied to another device.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }
}
