import Foundation
import Security

/// RSA PKCS#1 v1.5 + SHA-256, the same scheme the license server signs with. Key is PKCS#1 RSAPublicKey DER.
enum LicenseVerify {
    static func verify(payload: Data, sig: Data, pubPKCS1: Data) -> Bool {
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
        guard let key = SecKeyCreateWithData(pubPKCS1 as CFData, attrs as CFDictionary, nil) else { return false }
        return SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, payload as CFData, sig as CFData, nil)
    }
}
