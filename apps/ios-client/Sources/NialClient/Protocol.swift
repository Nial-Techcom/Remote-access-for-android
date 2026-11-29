import CryptoKit
import Foundation

/// Enveloppe de commande signée par le serveur (docs/protocole/README.md §3).
struct Envelope: Decodable, Equatable {
    var v: Int
    var id: String
    var type: String
    var deviceId: String
    var ts: Int64
    var exp: Int64
    var seq: Int64
    var nonce: String
    var payload: String
    var sig: String
}

enum Proto {
    static let version = 1

    static func sha256Hex(_ d: Data) -> String {
        SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
    }

    static func signingString(_ e: Envelope) -> String {
        ["nial-cmd", "\(e.v)", e.id, e.type, e.deviceId, "\(e.ts)", "\(e.exp)", "\(e.seq)", e.nonce, sha256Hex(Data(e.payload.utf8))]
            .joined(separator: "|")
    }

    static func authString(deviceId: String, nonce: String, ts: Int64) -> String {
        "nial-auth|1|\(deviceId)|\(nonce)|\(ts)"
    }

    /// Ed25519 avec la clé épinglée du serveur (SPKI DER base64 : 12 octets d'en-tête + 32 de clé).
    static func verifyServer(keyB64: String, message: Data, sigB64: String) -> Bool {
        guard let spki = Data(base64Encoded: keyB64), spki.count == 44,
              let sig = Data(base64Encoded: sigB64), sig.count == 64,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: spki.suffix(32))
        else { return false }
        return key.isValidSignature(sig, for: message)
    }

    static func verify(_ e: Envelope, serverKeyB64: String) -> Bool {
        verifyServer(keyB64: serverKeyB64, message: Data(signingString(e).utf8), sigB64: e.sig)
    }
}
