import Foundation

/// Données non secrètes de l'appareil. La clé privée reste dans le Keychain / Secure Enclave.
final class Store {
    private let d = UserDefaults.standard

    var serverURL: String? { get { d.string(forKey: "serverURL") } set { d.set(newValue, forKey: "serverURL") } }
    var deviceId: String? { get { d.string(forKey: "deviceId") } set { d.set(newValue, forKey: "deviceId") } }
    var serverKey: String? { get { d.string(forKey: "serverKey") } set { d.set(newValue, forKey: "serverKey") } }
    var mode: String { get { d.string(forKey: "mode") ?? "stream" } set { d.set(newValue, forKey: "mode") } }

    /// Dernier numéro de séquence traité : écrit avant l'exécution pour refuser tout rejeu, même après un arrêt brutal.
    var lastSeq: Int64 {
        get { Int64(d.string(forKey: "lastSeq") ?? "0") ?? 0 }
        set { d.set(String(newValue), forKey: "lastSeq"); d.synchronize() }
    }

    var isPaired: Bool { serverURL != nil && deviceId != nil && serverKey != nil }

    func clear() {
        for k in ["serverURL", "deviceId", "serverKey", "mode", "lastSeq"] { d.removeObject(forKey: k) }
        d.synchronize()
    }
}
