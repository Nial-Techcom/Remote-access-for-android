import AVFoundation
import Foundation
import Network
import UIKit

/// Connexion au serveur, vérification des commandes signées, exécution et remontée d'état.
/// Aucune commande n'est exécutée sans signature valide du serveur, sans expiration valide
/// et sans numéro de séquence strictement croissant.
@MainActor
final class Engine: ObservableObject {
    @Published var status = "Arrêté"
    @Published var paired = false
    @Published var running = false
    @Published var log: [String] = []

    /// Journal en mémoire (60 lignes) pour diagnostiquer sans Xcode. Jamais de jeton ni de lien.
    func note(_ msg: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        log.insert("\(f.string(from: Date())) \(msg)", at: 0)
        if log.count > 60 { log.removeLast() }
    }

    let store = Store()
    let links = LinkClient()
    let downloads: Downloads
    let player: PlayerController

    private let wsSession = URLSession(configuration: .default)
    private var task: URLSessionWebSocketTask?
    private var generation = 0
    private var ready = false
    private var attempt = 0
    private var stopping = true
    private var ticker: Task<Void, Never>?
    private let monitor = NWPathMonitor()
    private var netType = "none"

    init() {
        downloads = Downloads(links: links)
        player = PlayerController(store: store, downloads: downloads, links: links)
        paired = store.isPaired
        links.send = { [weak self] in self?.send($0) ?? false }
        downloads.report = { [weak self] in _ = self?.send($0) }
        downloads.onFinished = { [weak self] pid, ids, autoplay in
            guard autoplay else { return }
            try? self?.player.play(trackIds: ids, startIndex: 0, mode: "download", playlistId: pid)
        }
        player.onChange = { [weak self] in self?.pushState(["playback": self?.player.snapshot() ?? [:]]) }
        UIDevice.current.isBatteryMonitoringEnabled = true
        monitor.pathUpdateHandler = { [weak self] path in
            let t: String = path.status != .satisfied ? "none" : path.usesInterfaceType(.wifi) ? "wifi" : path.usesInterfaceType(.cellular) ? "cellular" : path.usesInterfaceType(.wiredEthernet) ? "ethernet" : "other"
            Task { @MainActor in self?.netType = t }
        }
        monitor.start(queue: DispatchQueue(label: "nial.net"))
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.pushState(["output": self?.outputState() ?? [:]]) }
        }
    }

    // MARK: cycle de vie

    func start() {
        guard store.isPaired else { status = "Non associé"; return }
        guard stopping else { return }
        stopping = false; running = true
        connect()
        ticker?.cancel()
        ticker = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, self.ready else { continue }
                n += 1
                self.pushState(n % 12 == 0 ? self.fullState() : ["playback": self.player.snapshot()])
            }
        }
    }

    func stop() {
        stopping = true; running = false; ready = false
        generation += 1
        task?.cancel(with: .normalClosure, reason: nil); task = nil
        ticker?.cancel()
        links.failAll()
        status = "Arrêté"
    }

    /// Association par code : enregistre la clé publique, mémorise l'identité du serveur (clé épinglée), puis se connecte.
    func pair(serverURL raw: String, code: String) async throws {
        let url = try Api.normalize(raw)
        let r = try await Api.register(serverURL: url, code: code, model: UIDevice.current.model, os: "iOS \(UIDevice.current.systemVersion)")
        store.serverURL = url; store.deviceId = r.deviceId; store.serverKey = r.serverKey; store.lastSeq = 0
        paired = true
        start()
    }

    func forget() {
        stop()
        player.stop()
        downloads.purgeAll()
        DeviceKey.delete()
        store.clear()
        paired = false
        status = "Arrêté"
    }

    /// Révocation : on efface les données et la clé, et on ne se reconnecte plus.
    private func wipe() {
        forget()
        status = "Appareil révoqué"
    }

    // MARK: connexion

    private func connect() {
        guard !stopping, let base = store.serverURL,
              let url = URL(string: base.replacingOccurrences(of: "https://", with: "wss://").replacingOccurrences(of: "http://", with: "ws://") + "/ws/device") else { return }
        generation += 1
        let gen = generation
        let t = wsSession.webSocketTask(with: url)
        task = t
        t.resume()
        status = "Connexion…"
        Task { await receiveLoop(t, gen) }
    }

    private func receiveLoop(_ t: URLSessionWebSocketTask, _ gen: Int) async {
        while gen == generation {
            do {
                let msg = try await t.receive()
                if gen != generation { return }
                if case .string(let s) = msg { handle(s, t) }
            } catch {
                break
            }
        }
        onGone(t, gen, code: t.closeCode.rawValue)
    }

    private func onGone(_ t: URLSessionWebSocketTask, _ gen: Int, code: Int) {
        guard gen == generation else { return }
        task = nil; ready = false
        links.failAll()
        note("connexion fermée (code \(code))")
        switch code {
        case 4001: wipe(); return
        case 4401: status = "Authentification refusée (vérifiez l'heure du téléphone)"; attempt = max(attempt, 4)
        default: status = "Déconnecté, nouvelle tentative…"
        }
        guard !stopping else { return }
        let base = min(60.0, pow(2.0, Double(min(attempt, 6))))
        attempt += 1
        let delay = base * (0.5 + Double.random(in: 0..<0.5))
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !self.stopping else { return }
            self.connect()
        }
    }

    private func handle(_ text: String, _ t: URLSessionWebSocketTask) {
        guard let m = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any], let type = m["type"] as? String else { return }
        switch type {
        case "hello":
            guard let id = store.deviceId, let nonce = m["nonce"] as? String else { return }
            let ts = Int64(Date().timeIntervalSince1970 * 1000)
            guard let sig = try? DeviceKey.sign(Data(Proto.authString(deviceId: id, nonce: nonce, ts: ts).utf8)) else { return }
            _ = send(["type": "auth", "deviceId": id, "ts": ts, "sig": sig.base64EncodedString()], on: t)
        case "ready", "pairing.approved":
            ready = true; attempt = 0; status = "Connecté"; note("connecté et authentifié")
            pushState(fullState())
        case "pairing.pending": status = "En attente de validation dans le Controller"; note("en attente de validation")
        case "links.response": links.onResponse(m)
        case "command": if let c = m["command"] as? [String: Any] { handleCommand(c) }
        default: break
        }
    }

    @discardableResult
    private func send(_ o: [String: Any], on t: URLSessionWebSocketTask? = nil) -> Bool {
        guard let t = t ?? task, let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) else { return false }
        t.send(.string(s)) { _ in }
        return true
    }

    private func ack(_ id: String, _ status: String, _ error: String? = nil) {
        var o: [String: Any] = ["type": "ack", "commandId": id, "status": status]
        if let e = error { o["error"] = String(e.prefix(300)) }
        send(o)
    }

    // MARK: commandes

    private func handleCommand(_ raw: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: raw),
              let env = try? JSONDecoder().decode(Envelope.self, from: data),
              let key = store.serverKey,
              env.v == Proto.version,
              env.deviceId == store.deviceId else { note("commande ignorée (illisible, version ou appareil)"); return }
        guard Proto.verify(env, serverKeyB64: key) else { note("commande REFUSÉE : signature invalide (\(env.type))"); return }
        guard Int64(Date().timeIntervalSince1970 * 1000) <= env.exp + 5000 else { note("commande ignorée : expirée (\(env.type)) — vérifiez l'heure du téléphone"); return }
        if env.seq <= store.lastSeq { note("commande déjà traitée (seq \(env.seq))"); ack(env.id, "done"); return }   // rejeu ou doublon : jamais exécuté
        store.lastSeq = env.seq
        guard let p = (try? JSONSerialization.jsonObject(with: Data(env.payload.utf8))) as? [String: Any] else { ack(env.id, "error", "charge invalide"); return }
        ack(env.id, "received")
        do { try execute(env.type, p); note("commande \(env.type) : ok"); ack(env.id, "done") } catch { note("commande \(env.type) : ERREUR \(error.localizedDescription)"); ack(env.id, "error", error.localizedDescription) }
    }

    private func execute(_ type: String, _ p: [String: Any]) throws {
        switch type {
        case "playback.play":
            guard let ids = p["trackIds"] as? [String], let mode = p["mode"] as? String else { throw ApiError(message: "charge invalide") }
            try player.play(trackIds: ids, startIndex: (p["startIndex"] as? Int) ?? 0, mode: mode, playlistId: p["playlistId"] as? String)
        case "playback.pause": player.pause()
        case "playback.resume": player.resume()
        case "playback.next": player.next()
        case "playback.prev": player.prev()
        case "playback.seek": player.seek(ms: (p["positionMs"] as? NSNumber)?.int64Value ?? 0)
        case "playback.volume": player.volume((p["level"] as? NSNumber)?.floatValue ?? 1)
        case "playback.mode": player.setMode((p["mode"] as? String) ?? "stream")
        case "download.manifest": try downloads.enqueue(p, autoplay: (p["autoplay"] as? Bool) ?? false)
        case "download.purge": downloads.purge(playlistId: p["playlistId"] as? String)
        case "device.revoked": wipe()
        case "screen.start", "screen.stop", "screen.signal", "input.gesture":
            throw ApiError(message: "Partage et contrôle d'écran non disponibles sur iOS (limites du système)")
        default: throw ApiError(message: "commande inconnue")
        }
    }

    // MARK: état

    private func pushState(_ s: [String: Any]) {
        guard ready else { return }
        send(["type": "state", "state": s])
    }

    private func fullState() -> [String: Any] {
        var s: [String: Any] = ["network": ["type": netType], "playback": player.snapshot(), "output": outputState(), "screenSharing": false, "appVersion": "0.8.0"]
        s["storage"] = ["freeBytes": downloads.freeBytes(), "usedByAppBytes": downloads.usedBytes()]
        let level = UIDevice.current.batteryLevel
        if level >= 0 {
            let st = UIDevice.current.batteryState
            s["battery"] = ["level": Double(level), "charging": st == .charging || st == .full]
        }
        return s
    }

    /// Sortie audio active (lecture seule : iOS ne permet pas de changer la sortie à distance).
    private func outputState() -> [String: Any] {
        guard let o = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return ["name": "Haut-parleur", "type": "speaker"] }
        let type: String
        switch o.portType {
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: type = "bluetooth"
        case .headphones, .usbAudio, .lineOut: type = "wired"
        case .builtInSpeaker, .builtInReceiver: type = "speaker"
        default: type = "other"
        }
        return ["name": String(o.portName.prefix(100)), "type": type]
    }
}
