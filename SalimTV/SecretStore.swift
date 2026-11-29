import Foundation
import Security
import CommonCrypto
import CryptoKit

/// Keychain storage for the saved login. Returns false/nil on any failure so callers can keep the old behaviour.
enum SecretStore {
    private static let service = "com.salimtv.ios.secrets"
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }
    @discardableResult static func set(_ key: String, _ data: Data) -> Bool {
        SecItemDelete(query(key) as CFDictionary)
        var q = query(key)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
    static func get(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? (out as? Data) : nil
    }
    static func remove(_ key: String) { SecItemDelete(query(key) as CFDictionary) }
}

/// PIN hashing. v2 = PBKDF2-HMAC-SHA256, 210k rounds, random salt. Legacy = bare SHA-256 of "salimtv:" + pin (64 hex chars); still accepted so existing PINs keep working.
enum PinCrypto {
    static let rounds: UInt32 = 210_000
    private static func hex(_ d: [UInt8]) -> String { d.map { String(format: "%02x", $0) }.joined() }
    private static func unhex(_ s: String) -> [UInt8]? {
        guard s.count % 2 == 0 else { return nil }
        var out = [UInt8](); var i = s.startIndex
        while i < s.endIndex { let j = s.index(i, offsetBy: 2); guard let b = UInt8(s[i..<j], radix: 16) else { return nil }; out.append(b); i = j }
        return out
    }
    private static func pbkdf(_ pin: String, _ salt: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 32)
        let pw = Array(pin.utf8)
        _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw.map { Int8(bitPattern: $0) }, pw.count, salt, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        return out
    }
    static func hash(_ pin: String) -> String {
        var salt = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, salt.count, &salt)
        return "v2:" + hex(salt) + ":" + hex(pbkdf(pin, salt))
    }
    static func isLegacy(_ stored: String) -> Bool { !stored.isEmpty && !stored.hasPrefix("v2:") }
    private static func legacy(_ pin: String) -> String { SHA256.hash(data: Data(("salimtv:" + pin).utf8)).map { String(format: "%02x", $0) }.joined() }
    static func verify(_ pin: String, _ stored: String) -> Bool {
        if stored.hasPrefix("v2:") {
            let p = stored.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard p.count == 3, let salt = unhex(p[1]), !salt.isEmpty else { return false }
            return hex(pbkdf(pin, salt)) == p[2]
        }
        return !stored.isEmpty && legacy(pin) == stored
    }
    static func legacyHashForTests(_ pin: String) -> String { legacy(pin) }
}
