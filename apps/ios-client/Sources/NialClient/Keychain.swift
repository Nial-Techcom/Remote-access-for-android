import CryptoKit
import Foundation
import Security

enum Keychain {
    private static let service = "fr.nial.client"

    static func get(_ account: String) -> Data? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func set(_ account: String, _ data: Data) {
        delete(account)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(q as CFDictionary)
    }
}

/// Clé ECDSA P-256 de l'appareil : Secure Enclave quand il est disponible (clé non exportable),
/// sinon clé logicielle protégée par le Keychain (simulateur).
enum DeviceKey {
    private static let account = "device-key"

    enum KeyError: Error { case unavailable }

    private static func create() throws -> Data {
        if SecureEnclave.isAvailable {
            guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil) else { throw KeyError.unavailable }
            let k = try SecureEnclave.P256.Signing.PrivateKey(accessControl: acl)
            return Data([1]) + k.dataRepresentation
        }
        return Data([2]) + P256.Signing.PrivateKey().rawRepresentation
    }

    private static func blob() throws -> Data {
        if let b = Keychain.get(account), b.count > 1 { return b }
        let b = try create()
        Keychain.set(account, b)
        return b
    }

    /// Clé publique au format SPKI DER (attendu par le serveur).
    static func publicKeySPKI() throws -> Data {
        let b = try blob()
        let body = b.dropFirst()
        if b.first == 1 { return try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: Data(body)).publicKey.derRepresentation }
        return try P256.Signing.PrivateKey(rawRepresentation: Data(body)).publicKey.derRepresentation
    }

    /// Signature ECDSA SHA-256 encodée en DER.
    static func sign(_ message: Data) throws -> Data {
        let b = try blob()
        let body = Data(b.dropFirst())
        if b.first == 1 { return try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: body).signature(for: message).derRepresentation }
        return try P256.Signing.PrivateKey(rawRepresentation: body).signature(for: message).derRepresentation
    }

    static func delete() { Keychain.delete(account) }
}
