// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only. The long-term pairing key lives in the Keychain, this device only, readable only while unlocked.
// It never syncs to iCloud and never leaves this iPhone.

import Foundation
import Security

struct AdminPairingRecord: Codable, Sendable {
    var deviceId: String
    var relayId: String
    var key: Data
    var pairedAt: Date
}

enum AdminKeychain {
    private static let service = "com.inly.hub.admin.pairing"
    private static let account = "mac-relay"

    static func load() -> AdminPairingRecord? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? AdminCoding.decode(AdminPairingRecord.self, d)
    }

    @discardableResult
    static func save(_ r: AdminPairingRecord) -> Bool {
        guard let d = try? AdminCoding.encode(r) else { return false }
        forget()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: d,
                                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                kSecAttrSynchronizable as String: false]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func forget() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}
