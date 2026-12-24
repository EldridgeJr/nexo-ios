import Foundation
import Security

extension Notification.Name {
    /// Posted when the backend rejects the session token (expired, account deleted elsewhere).
    static let nexoSessionExpired = Notification.Name("nexoSessionExpired")
}

/// Thread-safe, Keychain-backed storage for the signed-in user's session.
/// Read from any actor (backend client) and written by `AuthStore`.
final class SessionStore: @unchecked Sendable {
    static let shared = SessionStore()

    struct Session: Codable, Equatable {
        let token: String
        let userId: String
        /// Sign in with Apple user identifier, used to check credential revocation at launch.
        let appleUserId: String
    }

    private let lock = NSLock()
    private var cached: Session?
    private var loaded = false

    private let service = "com.eldridge.nexo.session"
    private let account = "current"

    var current: Session? {
        lock.lock(); defer { lock.unlock() }
        if !loaded {
            cached = readFromKeychain()
            loaded = true
        }
        return cached
    }

    var token: String? { current?.token }

    func save(_ session: Session) {
        lock.lock(); defer { lock.unlock() }
        cached = session
        loaded = true
        writeToKeychain(session)
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        cached = nil
        loaded = true
        SecItemDelete(baseQuery() as CFDictionary)
    }

    // MARK: - Keychain

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func readFromKeychain() -> Session? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    private func writeToKeychain(_ session: Session) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        SecItemDelete(baseQuery() as CFDictionary)
        var query = baseQuery()
        query[kSecValueData as String] = data
        // Readable after first unlock so background push handling can still reach the backend.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }
}
