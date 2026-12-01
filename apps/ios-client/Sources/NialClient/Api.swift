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
        let ok = s.hasPrefix("https://") || (s.hasPrefix("http://") && isLocalHost(String(s.dropFirst(7))))
        guard ok, s.count > 8 else { throw ApiError(message: "L'adresse doit commencer par https:// (http:// n'est accepté que pour une adresse locale : 192.168.x.x, 10.x, 172.16-31.x, .local)") }
        return s
    }

    /// Vrai pour localhost, *.local, *.lan, 10/8, 127/8, 172.16/12, 192.168/16 (port et chemin ignorés).
    static func isLocalHost(_ rest: String) -> Bool {
        let h = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)[0].split(separator: ":")[0].lowercased()
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".lan") { return true }
        let p = h.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4, h.split(separator: ".").count == 4, p.allSatisfy({ (0...255).contains($0) }) else { return false }
        return p[0] == 10 || p[0] == 127 || (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 192 && p[1] == 168)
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
