import Foundation
import Security
import CryptoKit

enum KeychainStore {
    private static let service = (Bundle.main.bundleIdentifier ?? "app.enjoymusic.ios") + ".session"
    private static let tokenAccount = "auth-token"
    private static let userAccount = "auth-user"

    static func audioKey() throws -> SymmetricKey {
        let account = "local-audio-v1"
        if let data = read(account: account), data.count == 32 { return SymmetricKey(data: data) }
        let key = SymmetricKey(size: .bits256)
        let fields: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: key.withUnsafeBytes { Data($0) }
        ]
        let result = SecItemAdd(fields as CFDictionary, nil)
        if result == errSecSuccess { return key }
        if result == errSecDuplicateItem, let data = read(account: account), data.count == 32 {
            return SymmetricKey(data: data)
        }
        throw URLError(.userAuthenticationRequired)
    }

    static func save(token: String, user: UserProfile) {
        write(Data(token.utf8), account: tokenAccount)
        if let encoded = try? JSONEncoder().encode(user) {
            write(encoded, account: userAccount)
        }
    }

    static func loadToken() -> String? {
        guard let data = read(account: tokenAccount),
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty else {
            return nil
        }
        return token
    }

    static func loadUser() -> UserProfile? {
        guard let data = read(account: userAccount) else { return nil }
        return try? JSONDecoder().decode(UserProfile.self, from: data)
    }

    static func inviteCodes(scope: String) -> [String: String] {
        guard let data = read(account: "invites." + scope) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    static func saveInviteCodes(_ codes: [String: String], scope: String) {
        let key = "invites." + scope
        if codes.isEmpty { delete(account: key) }
        else if let data = try? JSONEncoder().encode(codes) { write(data, account: key) }
    }

    static func clear() {
        delete(account: tokenAccount)
        delete(account: userAccount)
    }

    private static func write(_ data: Data, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func read(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    private static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
