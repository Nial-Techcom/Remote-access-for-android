package fr.nial.client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Base64
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import kotlin.math.min
import kotlin.random.Random

/**
 * Service de premier plan : connexion WebSocket au serveur, vérification des commandes signées,
 * exécution (lecteur, téléchargements) et remontée de l'état. Aucune commande n'est exécutée sans
 * signature valide du serveur, sans expiration valide et sans numéro de séquence strictement croissant.
 */
class NialService : Service() {
    companion object {
        @Volatile var status: String = "Arrêté"
        @Volatile var running: Boolean = false
        private const val CHANNEL = "nial"
        private const val NOTIF_ID = 1

        fun start(ctx: Context) { ctx.startForegroundService(Intent(ctx, NialService::class.java)) }
        fun stop(ctx: Context) { ctx.stopService(Intent(ctx, NialService::class.java)) }
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var store: Store
    private lateinit var links: LinkClient
    private lateinit var downloads: Downloads
    private lateinit var player: PlayerController
    private lateinit var audio: AudioManager

    @Volatile private var ws: WebSocket? = null
    @Volatile private var ready = false
    private var attempt = 0
    private var stopping = false
    private var tick = 0

    private val audioCallback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) { pushState(JSONObject().put("output", outputState())) }
        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) { pushState(JSONObject().put("output", outputState())) }
    }

    private val ticker = object : Runnable {
        override fun run() {
            if (stopping) return
            if (ready) {
                tick++
                if (tick % 12 == 0) pushState(fullState()) else pushState(JSONObject().put("playback", player.snapshot()))
            }
            main.postDelayed(this, 5000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        store = Store(this)
        audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        links = LinkClient { send(it) }
        downloads = Downloads(this, links, { send(it) }, { pid, ids, autoplay ->
            if (autoplay) main.post { try { player.play(ids, 0, "download", pid) } catch (e: Exception) { /* rien à lire */ } }
        })
        player = PlayerController(this, store, downloads, links) { if (ready) pushState(JSONObject().put("playback", player.snapshot())) }
        audio.registerAudioDeviceCallback(audioCallback, main)
        running = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "Connexion NIAL", NotificationManager.IMPORTANCE_LOW))
        val pi = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val n: Notification = Notification.Builder(this, CHANNEL)
            .setContentTitle("NIAL Client")
            .setContentText("Appareil géré à distance — connecté au serveur")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 29) startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK) else startForeground(NOTIF_ID, n)
        if (ws == null && !stopping) { status = "Connexion…"; connect() }
        main.removeCallbacks(ticker); main.postDelayed(ticker, 5000)
        return START_STICKY
    }

    override fun onDestroy() {
        stopping = true
        running = false
        status = "Arrêté"
        main.removeCallbacksAndMessages(null)
        ws?.close(1000, null); ws = null
        links.failAll()
        audio.unregisterAudioDeviceCallback(audioCallback)
        downloads.shutdown()
        player.release()
        super.onDestroy()
    }

    // ---------- connexion ----------

    private fun connect() {
        if (stopping || !store.isPaired) { status = "Non associé"; return }
        val client = Api.http.newBuilder().readTimeout(0, TimeUnit.MILLISECONDS).pingInterval(30, TimeUnit.SECONDS).build()
        val req = Request.Builder().url(store.serverUrl + "/ws/device").build()
        ws = client.newWebSocket(req, Listener())
    }

    private fun scheduleReconnect() {
        if (stopping) return
        val base = min(60_000L, 1000L shl min(attempt, 6))
        attempt++
        val delay = (base * (0.5 + Random.nextDouble() * 0.5)).toLong()
        main.postDelayed({ if (!stopping) connect() }, delay)
    }

    private inner class Listener : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) { if (webSocket === ws) { status = "Authentification…"; NialLog.add("connexion ouverte") } }

        override fun onMessage(webSocket: WebSocket, text: String) {
            if (webSocket !== ws) return
            val m = try { JSONObject(text) } catch (e: Exception) { return }
            when (m.optString("type")) {
                "hello" -> onHello(webSocket, m)
                "ready" -> onReady()
                "pairing.pending" -> { status = "En attente de validation dans le Controller"; NialLog.add("en attente de validation") }
                "pairing.approved" -> onReady()
                "links.response" -> links.onResponse(m)
                "command" -> m.optJSONObject("command")?.let { handleCommand(it) }
            }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) { webSocket.close(code, null) }
        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) { onGone(webSocket, code) }
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { onGone(webSocket, -1) }
    }

    private fun onHello(webSocket: WebSocket, m: JSONObject) {
        val deviceId = store.deviceId ?: return
        val ts = System.currentTimeMillis()
        val sig = DeviceKey.sign(Protocol.authString(deviceId, m.getString("nonce"), ts).toByteArray(Charsets.UTF_8))
        webSocket.send(JSONObject().put("type", "auth").put("deviceId", deviceId).put("ts", ts).put("sig", Base64.encodeToString(sig, Base64.NO_WRAP)).toString())
    }

    private fun onReady() {
        ready = true; attempt = 0; status = "Connecté"; NialLog.add("connecté et authentifié")
        main.post { pushState(fullState()) }
    }

    private fun onGone(webSocket: WebSocket, code: Int) {
        if (webSocket !== ws) return
        ws = null; ready = false
        links.failAll()
        NialLog.add("connexion fermée (code $code)")
        when (code) {
            4001 -> main.post { wipe() }
            4401 -> { status = "Authentification refusée (vérifiez l'heure du téléphone)"; attempt = maxOf(attempt, 4); scheduleReconnect() }
            else -> { status = "Déconnecté, nouvelle tentative…"; scheduleReconnect() }
        }
    }

    private fun send(o: JSONObject): Boolean = ws?.send(o.toString()) ?: false

    private fun ack(id: String, st: String, error: String? = null) {
        val o = JSONObject().put("type", "ack").put("commandId", id).put("status", st)
        if (error != null) o.put("error", error.take(300))
        send(o)
    }

    // ---------- commandes ----------

    private fun handleCommand(raw: JSONObject) {
        val env = try { Envelope.parse(raw) } catch (e: Exception) { NialLog.add("commande illisible, ignorée"); return }
        val key = store.serverKey ?: return
        if (env.v != Protocol.VERSION) { NialLog.add("commande ignorée : version ${env.v}"); return }
        if (env.deviceId != store.deviceId) { NialLog.add("commande ignorée : autre appareil"); return }
        if (!Protocol.verifyEnvelope(env, key)) { NialLog.add("commande REFUSÉE : signature invalide (${env.type})"); return }
        if (System.currentTimeMillis() > env.exp + 5000) { NialLog.add("commande ignorée : expirée (${env.type}) — vérifiez l'heure du téléphone"); return }
        if (env.seq <= store.lastSeq) { NialLog.add("commande déjà traitée (seq ${env.seq})"); ack(env.id, "done"); return }   // rejeu ou doublon : jamais exécuté
        store.lastSeq = env.seq
        val payload = try { JSONObject(env.payload) } catch (e: Exception) { ack(env.id, "error", "charge invalide"); return }
        ack(env.id, "received")
        main.post {
            try {
                execute(env.type, payload)
                NialLog.add("commande ${env.type} : ok")
                ack(env.id, "done")
            } catch (e: Exception) {
                NialLog.add("commande ${env.type} : ERREUR ${e.message}")
                ack(env.id, "error", e.message ?: "erreur")
            }
        }
    }

    private fun execute(type: String, p: JSONObject) {
        when (type) {
            "playback.play" -> {
                val a = p.getJSONArray("trackIds")
                player.play(List(a.length()) { a.getString(it) }, p.optInt("startIndex", 0), p.getString("mode"), p.optString("playlistId").ifEmpty { null })
            }
            "playback.pause" -> player.pause()
            "playback.resume" -> player.resume()
            "playback.next" -> player.next()
            "playback.prev" -> player.prev()
            "playback.seek" -> player.seek(p.getLong("positionMs"))
            "playback.volume" -> player.volume(p.getDouble("level").toFloat())
            "playback.mode" -> player.setMode(p.getString("mode"))
            "download.manifest" -> downloads.enqueue(p, p.optBoolean("autoplay", false))
            "download.purge" -> downloads.purge(p.optString("playlistId").ifEmpty { null })
            "device.revoked" -> wipe()
            "screen.start", "screen.stop", "screen.signal", "input.gesture" ->
                throw UnsupportedOperationException("Partage et contrôle d'écran non pris en charge par cette version")
            else -> throw UnsupportedOperationException("commande inconnue")
        }
    }

    /** Révocation : on efface les données, la clé, et on ne se reconnecte plus. */
    private fun wipe() {
        NialLog.add("appareil révoqué : données effacées")
        stopping = true
        status = "Appareil révoqué"
        ws?.close(1000, null); ws = null
        player.stop()
        downloads.purgeAll()
        try { DeviceKey.delete() } catch (e: Exception) { /* déjà absente */ }
        store.clear()
        stopSelf()
    }

    // ---------- état ----------

    private fun pushState(state: JSONObject) {
        if (!ready) return
        send(JSONObject().put("type", "state").put("state", state))
    }

    private fun fullState(): JSONObject {
        val s = JSONObject()
        batteryState()?.let { s.put("battery", it) }
        s.put("network", JSONObject().put("type", networkType()))
        s.put("playback", player.snapshot())
        s.put("output", outputState())
        s.put("storage", JSONObject().put("freeBytes", downloads.freeBytes()).put("usedByAppBytes", downloads.usedBytes()))
        s.put("screenSharing", false)
        s.put("appVersion", BuildConfigVersion.NAME)
        return s
    }

    private fun batteryState(): JSONObject? {
        val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return null
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
        if (level < 0 || scale <= 0) return null
        val st = i.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
        val charging = st == BatteryManager.BATTERY_STATUS_CHARGING || st == BatteryManager.BATTERY_STATUS_FULL
        return JSONObject().put("level", level.toDouble() / scale).put("charging", charging)
    }

    private fun networkType(): String {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return "none"
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            else -> "other"
        }
    }

    /** Sortie audio active : Bluetooth > filaire > haut-parleur. Lecture seule (le changement de sortie n'est pas géré ici). */
    private fun outputState(): JSONObject {
        val devs = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        fun name(d: AudioDeviceInfo): String = try { d.productName?.toString().orEmpty().ifEmpty { "Audio" } } catch (e: SecurityException) { "Audio" }
        val bt = devs.firstOrNull { it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || it.type == AudioDeviceInfo.TYPE_BLE_HEADSET || it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER }
        if (bt != null) return JSONObject().put("name", name(bt).take(100)).put("type", "bluetooth")
        val wired = devs.firstOrNull { it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET || it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES || it.type == AudioDeviceInfo.TYPE_USB_HEADSET || it.type == AudioDeviceInfo.TYPE_USB_DEVICE }
        if (wired != null) return JSONObject().put("name", name(wired).take(100)).put("type", "wired")
        return JSONObject().put("name", "Haut-parleur").put("type", "speaker")
    }
}

object BuildConfigVersion { const val NAME = "0.4.0" }
