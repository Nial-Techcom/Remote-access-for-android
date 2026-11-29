import Foundation

struct Link {
    let url: URL
    let expiresAt: Int64
}

/// Demande de liens signés au serveur par la WebSocket (links.request / links.response).
/// Les liens sont des jetons porteurs : jamais journalisés, jamais gardés au-delà de leur expiration.
@MainActor
final class LinkClient {
    var send: (([String: Any]) -> Bool)?
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var cache: [String: Link] = [:]

    func onResponse(_ m: [String: Any]) {
        guard let id = m["reqId"] as? String, let c = pending.removeValue(forKey: id) else { return }
        c.resume(returning: (m["links"] as? [String: Any]) ?? [:])
    }

    func failAll() {
        let all = pending
        pending.removeAll()
        for (_, c) in all { c.resume(throwing: ApiError(message: "Connexion au serveur perdue")) }
    }

    func request(kind: String, ids: [String]) async throws -> [String: Link] {
        let reqId = UUID().uuidString
        let raw: [String: Any] = try await withCheckedThrowingContinuation { cont in
            pending[reqId] = cont
            let ok = send?(["type": "links.request", "reqId": reqId, "kind": kind, "ids": ids]) ?? false
            if !ok {
                pending.removeValue(forKey: reqId)
                cont.resume(throwing: ApiError(message: "Pas de connexion au serveur"))
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if let c = self?.pending.removeValue(forKey: reqId) { c.resume(throwing: ApiError(message: "Pas de réponse du serveur pour les liens")) }
            }
        }
        var out: [String: Link] = [:]
        for id in ids {
            if let o = raw[id] as? [String: Any], let u = o["url"] as? String, let url = URL(string: u), let exp = (o["expiresAt"] as? NSNumber)?.int64Value {
                out[id] = Link(url: url, expiresAt: exp)
            }
        }
        return out
    }

    /// Lien de flux, gardé jusqu'à 60 s avant son expiration.
    func stream(_ id: String) async throws -> URL {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let l = cache["stream:" + id], l.expiresAt - 60_000 > now { return l.url }
        guard let l = try await request(kind: "stream", ids: [id])[id] else { throw ApiError(message: "Piste non autorisée pour cet appareil") }
        cache["stream:" + id] = l
        return l.url
    }
}
