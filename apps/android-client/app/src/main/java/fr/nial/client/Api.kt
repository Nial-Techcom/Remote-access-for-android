package fr.nial.client

import android.util.Base64
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit

object Api {
    val http: OkHttpClient = OkHttpClient.Builder()
        .followSslRedirects(false)
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()

    /** Normalise l'adresse du serveur : HTTPS obligatoire, sans chemin final. */
    fun normalizeServerUrl(raw: String): String {
        val s = raw.trim().trimEnd('/')
        require(s.startsWith("https://") || (s.startsWith("http://") && isLocalHost(s.removePrefix("http://")))) {
            "L'adresse doit commencer par https:// (http:// n'est accepté que pour une adresse locale : 192.168.x.x, 10.x, 172.16-31.x, .local)"
        }
        require(s.length > 8) { "Adresse invalide" }
        return s
    }

    /** Vrai pour localhost, *.local, *.lan, 10/8, 127/8, 172.16/12, 192.168/16 (le port et le chemin sont ignorés). */
    fun isLocalHost(hostAndRest: String): Boolean {
        val h = hostAndRest.substringBefore('/').substringBefore(':').lowercase()
        if (h == "localhost" || h.endsWith(".local") || h.endsWith(".lan")) return true
        val p = h.split('.')
        if (p.size != 4) return false
        val n = p.map { it.toIntOrNull() ?: return false }
        if (n.any { it !in 0..255 }) return false
        return n[0] == 10 || n[0] == 127 || (n[0] == 172 && n[1] in 16..31) || (n[0] == 192 && n[1] == 168)
    }

    class Registered(val deviceId: String, val serverKey: String)

    /** Association : code à usage unique + clé publique de l'appareil. Appel bloquant (hors thread principal). */
    fun register(serverUrl: String, code: String, model: String, os: String): Registered {
        val pub = Base64.encodeToString(DeviceKey.publicKeySpki(), Base64.NO_WRAP)
        val body = JSONObject().put("code", code.trim()).put("publicKey", pub).put("model", model.take(80)).put("os", os.take(40))
        val req = Request.Builder().url("$serverUrl/api/pairing/register")
            .post(body.toString().toRequestBody("application/json".toMediaType())).build()
        http.newCall(req).execute().use { r ->
            val text = r.body?.string().orEmpty()
            if (!r.isSuccessful) {
                val msg = try { JSONObject(text).optString("error", "") } catch (e: Exception) { "" }
                throw IOException(if (msg.isNotEmpty()) msg else "Erreur ${r.code}")
            }
            val o = JSONObject(text)
            return Registered(o.getString("deviceId"), o.getString("serverPublicKey"))
        }
    }
}
