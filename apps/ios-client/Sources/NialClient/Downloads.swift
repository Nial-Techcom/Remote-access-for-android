import CryptoKit
import Foundation

/// Téléchargements hors ligne (docs/protocole §5) : reprise par Range, fichier .part, SHA-256, renommage final.
/// Un fichier dont l'empreinte ne correspond pas n'est jamais conservé ni lu.
@MainActor
final class Downloads {
    struct Track { let id: String; let size: Int64; let sha256: String; let suffix: String }

    private let dir: URL
    private let metaURL: URL
    private let refsURL: URL
    private let links: LinkClient
    private var cancelled = false
    private var task: Task<Void, Never>?
    var report: (([String: Any]) -> Void)?
    var onFinished: ((String, [String], Bool) -> Void)?

    init(links: LinkClient) {
        self.links = links
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("music", isDirectory: true)
        metaURL = base.appendingPathComponent("meta.json")
        refsURL = base.appendingPathComponent("refs.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var d = dir
        var rv = URLResourceValues(); rv.isExcludedFromBackup = true
        try? d.setResourceValues(rv)
    }

    private static func validId(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 64 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }
    private static func validSuffix(_ s: String) -> Bool { !s.isEmpty && s.count <= 10 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    func fileFor(_ id: String) -> URL? {
        guard Self.validId(id), let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return nil }
        return items.first { $0.lastPathComponent.hasPrefix(id + ".") && $0.pathExtension != "part" }
    }

    func meta(_ id: String) -> [String: String]? { (readJSON(metaURL)[id]) as? [String: String] }

    func usedBytes() -> Int64 {
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return items.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func freeBytes() -> Int64 {
        let v = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    private func readJSON(_ url: URL) -> [String: Any] {
        guard let d = try? Data(contentsOf: url), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }
    private func writeJSON(_ url: URL, _ o: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: o) { try? d.write(to: url, options: .atomic) }
    }

    /// Valide le manifeste (espace disque) puis lance le téléchargement en arrière-plan.
    func enqueue(_ p: [String: Any], autoplay: Bool) throws {
        guard let playlistId = p["playlistId"] as? String, let arr = p["tracks"] as? [[String: Any]] else { throw ApiError(message: "manifeste invalide") }
        var tracks: [Track] = []
        var meta = readJSON(metaURL)
        for t in arr {
            guard let id = t["id"] as? String, Self.validId(id), let size = (t["size"] as? NSNumber)?.int64Value, let sha = t["sha256"] as? String else { throw ApiError(message: "piste invalide") }
            let suffix = (t["suffix"] as? String).flatMap { Self.validSuffix($0) ? $0 : nil } ?? "bin"
            tracks.append(Track(id: id, size: size, sha256: sha, suffix: suffix))
            meta[id] = ["title": (t["title"] as? String) ?? "", "artist": (t["artist"] as? String) ?? "", "album": (t["album"] as? String) ?? "", "coverId": (t["coverId"] as? String) ?? ""]
        }
        let needed = tracks.filter { t in
            let size = fileFor(t.id).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.map { Int64($0) }
            return size != t.size
        }.reduce(Int64(0)) { $0 + $1.size }
        if needed + 50 * 1024 * 1024 > freeBytes() { throw ApiError(message: "Espace insuffisant") }
        writeJSON(metaURL, meta)
        var refs = readJSON(refsURL); refs[playlistId] = tracks.map { $0.id }; writeJSON(refsURL, refs)
        cancelled = false
        let previous = task
        task = Task { [weak self] in
            await previous?.value
            await self?.run(playlistId: playlistId, tracks: tracks, autoplay: autoplay)
        }
    }

    private func run(playlistId: String, tracks: [Track], autoplay: Bool) async {
        var done = 0, failed = 0
        var bytes: Int64 = 0
        var last = Date.distantPast
        func progress() {
            report?(["type": "download.progress", "playlistId": playlistId, "done": done, "total": tracks.count, "bytes": bytes, "failed": failed])
        }
        for t in tracks {
            if cancelled { return }
            if await ensure(t) { done += 1; bytes += t.size } else { failed += 1 }
            if Date().timeIntervalSince(last) >= 1 { last = Date(); progress() }
        }
        sweep()
        progress()
        if failed < tracks.count { onFinished?(playlistId, tracks.map { $0.id }, autoplay) }
    }

    private func ensure(_ t: Track) async -> Bool {
        let fm = FileManager.default
        let final = dir.appendingPathComponent("\(t.id).\(t.suffix)")
        if let s = try? final.resourceValues(forKeys: [.fileSizeKey]).fileSize, Int64(s) == t.size { return true }
        let part = dir.appendingPathComponent("\(t.id).\(t.suffix).part")
        for _ in 0..<3 {
            if cancelled { return false }
            do {
                guard let link = try await links.request(kind: "download", ids: [t.id])[t.id] else { return false }
                var offset = Int64((try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                if offset > t.size { try? fm.removeItem(at: part); offset = 0 }
                var req = URLRequest(url: link.url)
                if offset > 0 { req.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
                let (stream, res) = try await Api.session.bytes(for: req)
                let code = (res as? HTTPURLResponse)?.statusCode ?? 0
                if code == 416 { if offset != t.size { try? fm.removeItem(at: part) } }
                else {
                    if code == 200 { offset = 0 } else if code != 206 { throw ApiError(message: "HTTP \(code)") }
                    if offset == 0 { fm.createFile(atPath: part.path, contents: nil) }
                    let h = try FileHandle(forWritingTo: part)
                    defer { try? h.close() }
                    if offset > 0 { try h.seekToEnd() } else { try h.truncate(atOffset: 0) }
                    var buf = Data(); buf.reserveCapacity(64 * 1024)
                    for try await b in stream {
                        if cancelled { return false }
                        buf.append(b)
                        if buf.count >= 64 * 1024 { try h.write(contentsOf: buf); buf.removeAll(keepingCapacity: true) }
                    }
                    if !buf.isEmpty { try h.write(contentsOf: buf) }
                }
                let size = Int64((try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1)
                if size == t.size {
                    if try sha256(part) == t.sha256 {
                        try? fm.removeItem(at: final)
                        try fm.moveItem(at: part, to: final)
                        return true
                    }
                    try? fm.removeItem(at: part)   // empreinte différente : jamais lu
                    return false
                }
            } catch {
                continue   // nouvelle tentative : le .part est conservé pour la reprise
            }
        }
        return false
    }

    private func sha256(_ url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hasher = SHA256()
        while let chunk = try h.read(upToCount: 64 * 1024), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Supprime les pistes qu'aucune playlist locale ne référence plus.
    private func sweep() {
        var keep = Set<String>()
        for (_, v) in readJSON(refsURL) { for id in (v as? [String]) ?? [] { keep.insert(id) } }
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] {
            let id = f.lastPathComponent.components(separatedBy: ".").first ?? ""
            if !keep.contains(id) { try? FileManager.default.removeItem(at: f) }
        }
    }

    func purge(playlistId: String?) {
        guard let pid = playlistId else { purgeAll(); return }
        var refs = readJSON(refsURL); refs.removeValue(forKey: pid); writeJSON(refsURL, refs)
        sweep()
    }

    func purgeAll() {
        cancelled = true
        for f in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
        try? FileManager.default.removeItem(at: refsURL)
        try? FileManager.default.removeItem(at: metaURL)
    }

    func cancel() { cancelled = true }
}
