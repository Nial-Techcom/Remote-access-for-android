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
        require(s.startsWith("https://")) { "L'adresse doit commencer par https://" }
        require(s.length > 10) { "Adresse invalide" }
        return s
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
