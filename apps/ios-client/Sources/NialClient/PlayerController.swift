import AVFoundation
import Foundation

/// Lecteur AVPlayer. Chaque piste est résolue au moment de la lire (fichier local ou lien signé fraîchement
/// demandé) : les liens sont ainsi toujours valides et le mode hybride choisit le local d'abord.
@MainActor
final class PlayerController {
    private let player = AVPlayer()
    private let store: Store
    private let downloads: Downloads
    private let links: LinkClient
    private var ids: [String] = []
    private var index = 0
    private var failed = false
    private var loadTask: Task<Void, Never>?
    private(set) var playlistId: String?
    var onChange: (() -> Void)?

    init(store: Store, downloads: Downloads, links: LinkClient) {
        self.store = store; self.downloads = downloads; self.links = links
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.advance() }
        }
    }

    func play(trackIds: [String], startIndex: Int, mode: String, playlistId: String?) throws {
        store.mode = mode
        let usable = mode == "download" ? trackIds.filter { downloads.fileFor($0) != nil } : trackIds
        guard !usable.isEmpty else { throw ApiError(message: "Aucune piste téléchargée") }
        let startId = startIndex < trackIds.count ? trackIds[startIndex] : nil
        ids = usable
        index = max(0, usable.firstIndex(of: startId ?? "") ?? 0)
        self.playlistId = playlistId
        try? AVAudioSession.sharedInstance().setActive(true)
        load()
    }

    private func resolve(_ id: String) async throws -> URL {
        let mode = store.mode
        if mode != "stream", let local = downloads.fileFor(id) { return local }
        if mode == "download" { throw ApiError(message: "Piste non téléchargée") }
        return try await links.stream(id)
    }

    private func load() {
        loadTask?.cancel()
        guard index >= 0, index < ids.count else { return }
        let id = ids[index]
        failed = false
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let url = try await self.resolve(id)
                if Task.isCancelled { return }
                self.player.replaceCurrentItem(with: AVPlayerItem(url: url))
                self.player.play()
            } catch {
                self.failed = true
                self.advance()
            }
            self.onChange?()
        }
        onChange?()
    }

    private func advance() {
        if index + 1 < ids.count { index += 1; load() } else { onChange?() }
    }

    func pause() { player.pause(); onChange?() }
    func resume() { if player.currentItem == nil, !ids.isEmpty { load() } else { player.play() }; onChange?() }
    func next() { advance() }
    func prev() { if index > 0 { index -= 1; load() } else { player.seek(to: .zero) } }
    func seek(ms: Int64) { player.seek(to: CMTime(value: ms, timescale: 1000)) }
    func volume(_ v: Float) { player.volume = max(0, min(1, v)) }
    func setMode(_ m: String) { store.mode = m; onChange?() }
    func stop() { loadTask?.cancel(); player.pause(); player.replaceCurrentItem(with: nil); ids = []; playlistId = nil }

    func snapshot() -> [String: Any] {
        var status = "idle"
        if !ids.isEmpty {
            if failed && player.currentItem == nil { status = "error" }
            else if player.timeControlStatus == .playing { status = "playing" }
            else if player.timeControlStatus == .waitingToPlayAtSpecifiedRate { status = "buffering" }
            else { status = "paused" }
        }
        var o: [String: Any] = ["status": status, "mode": store.mode, "volume": Double(player.volume)]
        if let p = playlistId { o["playlistId"] = p }
        if status != "idle", index < ids.count {
            let id = ids[index]
            o["trackId"] = id
            if let m = downloads.meta(id) { for k in ["title", "artist", "album", "coverId"] { if let v = m[k], !v.isEmpty { o[k] = v } } }
            let pos = player.currentTime().seconds
            if pos.isFinite { o["positionMs"] = Int64(max(0, pos * 1000)) }
            if let d = player.currentItem?.duration.seconds, d.isFinite { o["durationMs"] = Int64(max(0, d * 1000)) }
            o["source"] = (store.mode != "stream" && downloads.fileFor(id) != nil) ? "local" : "stream"
        }
        return o
    }
}
