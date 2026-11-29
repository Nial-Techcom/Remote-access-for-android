import Foundation

struct ApiError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Api {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    /// HTTPS obligatoire, sans « / » final.
    static func normalize(_ raw: String) throws -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard s.hasPrefix("https://"), s.count > 10 else { throw ApiError(message: "L'adresse doit commencer par https://") }
        return s
    }

    /// Association : code à usage unique + clé publique de l'appareil.
    static func register(serverURL: String, code: String, model: String, os: String) async throws -> (deviceId: String, serverKey: String) {
        let pub = try DeviceKey.publicKeySPKI().base64EncodedString()
        var req = URLRequest(url: URL(string: serverURL + "/api/pairing/register")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["code": code.trimmingCharacters(in: .whitespaces), "publicKey": pub, "model": String(model.prefix(80)), "os": String(os.prefix(40))])
        let (data, res) = try await session.data(for: req)
        let status = (res as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(status), let id = obj?["deviceId"] as? String, let key = obj?["serverPublicKey"] as? String else {
            throw ApiError(message: (obj?["error"] as? String) ?? "Erreur \(status)")
        }
        return (id, key)
    }
}
