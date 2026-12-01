package fr.nial.client

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.Gravity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.ScrollView
import android.widget.Toast
import android.graphics.Typeface
import android.view.ViewGroup

/** Écran minimal : association par code, état de la connexion, arrêt et oubli du serveur. */
class MainActivity : Activity() {
    private lateinit var store: Store
    private lateinit var info: TextView
    private lateinit var server: EditText
    private lateinit var code: EditText
    private lateinit var pairBtn: Button
    private lateinit var toggleBtn: Button
    private lateinit var forgetBtn: Button
    private lateinit var logView: TextView
    private val main = Handler(Looper.getMainLooper())

    private val refresh = object : Runnable {
        override fun run() { render(); main.postDelayed(this, 1000) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = Store(this)
        val pad = (16 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad * 2, pad, pad); gravity = Gravity.TOP }
        fun tv(t: String, size: Float = 16f) = TextView(this).apply { text = t; textSize = size }
        root.addView(tv("NIAL Client", 24f))
        info = tv("")
        root.addView(info)
        server = EditText(this).apply { hint = "https://nial.exemple.fr ou http://192.168.1.129:8080"; inputType = InputType.TYPE_TEXT_VARIATION_URI; setSingleLine() }
        code = EditText(this).apply { hint = "Code d'association"; inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS; setSingleLine() }
        pairBtn = Button(this).apply { text = "Associer cet appareil"; setOnClickListener { pair() } }
        toggleBtn = Button(this).apply { setOnClickListener { if (NialService.running) NialService.stop(this@MainActivity) else NialService.start(this@MainActivity) } }
        forgetBtn = Button(this).apply { text = "Oublier ce serveur"; setOnClickListener { forget() } }
        listOf(server, code, pairBtn, toggleBtn, forgetBtn).forEach { root.addView(it) }
        logView = TextView(this).apply { textSize = 11f; typeface = Typeface.MONOSPACE }
        root.addView(tv("Journal (60 dernières lignes)", 13f))
        root.addView(ScrollView(this).apply { addView(logView) }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(root)
        askPermissions()
    }

    override fun onResume() { super.onResume(); main.post(refresh) }
    override fun onPause() { main.removeCallbacks(refresh); super.onPause() }

    private fun askPermissions() {
        val wanted = ArrayList<String>()
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) wanted.add(Manifest.permission.POST_NOTIFICATIONS)
        if (Build.VERSION.SDK_INT >= 31 && checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) wanted.add(Manifest.permission.BLUETOOTH_CONNECT)
        if (wanted.isNotEmpty()) requestPermissions(wanted.toTypedArray(), 1)
    }

    private fun render() {
        val paired = store.isPaired
        info.text = if (paired) "Serveur : ${store.serverUrl}\nAppareil : ${store.deviceId}\nÉtat : ${NialService.status}" else "Non associé. Dans le Controller, créez un code d'association, puis saisissez l'adresse du serveur et le code ci-dessous."
        server.isEnabled = !paired; code.isEnabled = !paired; pairBtn.isEnabled = !paired
        toggleBtn.isEnabled = paired
        toggleBtn.text = if (NialService.running) "Arrêter la connexion" else "Démarrer la connexion"
        forgetBtn.isEnabled = paired
        logView.text = NialLog.text()
    }

    private fun pair() {
        val url = try { Api.normalizeServerUrl(server.text.toString()) } catch (e: IllegalArgumentException) { toast(e.message ?: "Adresse invalide"); return }
        val c = code.text.toString().trim()
        if (c.length < 6) { toast("Code trop court"); return }
        pairBtn.isEnabled = false
        Thread {
            try {
                val r = Api.register(url, c, Build.MODEL ?: "Android", "Android ${Build.VERSION.RELEASE}")
                store.serverUrl = url; store.deviceId = r.deviceId; store.serverKey = r.serverKey; store.lastSeq = 0
                runOnUiThread { toast("Associé. Validez l'appareil dans le Controller."); NialService.start(this); render() }
            } catch (e: Exception) {
                runOnUiThread { toast("Échec : ${e.message}"); pairBtn.isEnabled = true }
            }
        }.start()
    }

    private fun forget() {
        NialService.stop(this)
        try { DeviceKey.delete() } catch (e: Exception) { /* absente */ }
        store.clear()
        render()
    }

    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()
}
