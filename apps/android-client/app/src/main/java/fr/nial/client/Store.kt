package fr.nial.client

import android.content.Context
import android.content.SharedPreferences

/** Données non secrètes de l'appareil. La clé privée, elle, reste dans le Keystore. */
class Store(ctx: Context) {
    private val p: SharedPreferences = ctx.applicationContext.getSharedPreferences("nial", Context.MODE_PRIVATE)

    var serverUrl: String?
        get() = p.getString("serverUrl", null)
        set(v) { p.edit().putString("serverUrl", v).apply() }
    var deviceId: String?
        get() = p.getString("deviceId", null)
        set(v) { p.edit().putString("deviceId", v).apply() }
    var serverKey: String?
        get() = p.getString("serverKey", null)
        set(v) { p.edit().putString("serverKey", v).apply() }
    var mode: String
        get() = p.getString("mode", "stream") ?: "stream"
        set(v) { p.edit().putString("mode", v).apply() }

    /** Dernier numéro de séquence traité. Écrit de façon synchrone AVANT l'exécution : un rejeu est refusé même après un crash. */
    var lastSeq: Long
        get() = p.getLong("lastSeq", 0L)
        set(v) { p.edit().putLong("lastSeq", v).commit() }

    val isPaired: Boolean get() = serverUrl != null && deviceId != null && serverKey != null

    fun clear() { p.edit().clear().commit() }
}
