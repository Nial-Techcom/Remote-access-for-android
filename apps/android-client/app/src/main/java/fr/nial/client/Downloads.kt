package fr.nial.client

import android.content.Context
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Téléchargements hors ligne (docs/protocole §5) : reprise par Range, fichier .part, vérification SHA-256,
 * renommage final. Un fichier dont l'empreinte ne correspond pas n'est jamais conservé ni lu.
 */
class Downloads(
    ctx: Context,
    private val links: LinkClient,
    private val report: (JSONObject) -> Unit,
    private val onFinished: (playlistId: String, trackIds: List<String>, autoplay: Boolean) -> Unit,
) {
    private val dir = File(ctx.filesDir, "music").apply { mkdirs() }
    private val metaFile = File(ctx.filesDir, "meta.json")
    private val refsFile = File(ctx.filesDir, "refs.json")
    private val exec = Executors.newSingleThreadExecutor()
    private val idRe = Regex("^[A-Za-z0-9_-]{1,64}$")
    private val suffixRe = Regex("^[A-Za-z0-9]{1,10}$")
    @Volatile private var cancelled = false
    private val lock = Any()

    class Track(val id: String, val size: Long, val sha256: String, val suffix: String)

    fun fileFor(id: String): File? {
        if (!idRe.matches(id)) return null
        return dir.listFiles { f -> f.name.startsWith("$id.") && !f.name.endsWith(".part") }?.firstOrNull()
    }

    fun meta(id: String): JSONObject? = synchronized(lock) { readJson(metaFile).optJSONObject(id) }

    fun usedBytes(): Long = dir.listFiles()?.sumOf { it.length() } ?: 0L

    fun freeBytes(): Long = dir.usableSpace

    private fun readJson(f: File): JSONObject = try { if (f.exists()) JSONObject(f.readText()) else JSONObject() } catch (e: Exception) { JSONObject() }

    private fun writeJson(f: File, o: JSONObject) {
        val tmp = File(f.path + ".tmp")
        tmp.writeText(o.toString())
        tmp.renameTo(f)
    }

    /**
     * Valide le manifeste (espace disque) puis lance le téléchargement en arrière-plan.
     * Lève IOException si l'espace manque : la commande sera acquittée en erreur.
     */
    fun enqueue(payload: JSONObject, autoplay: Boolean) {
        val playlistId = payload.getString("playlistId")
        val arr = payload.getJSONArray("tracks")
        val tracks = ArrayList<Track>()
        val metaIn = ArrayList<Pair<String, JSONObject>>()
        for (i in 0 until arr.length()) {
            val t = arr.getJSONObject(i)
            val id = t.getString("id")
            require(idRe.matches(id)) { "identifiant de piste invalide" }
            val suffix = t.optString("suffix").let { if (suffixRe.matches(it)) it else "bin" }
            tracks.add(Track(id, t.getLong("size"), t.getString("sha256"), suffix))
            metaIn.add(id to JSONObject().put("title", t.optString("title")).put("artist", t.optString("artist")).put("album", t.optString("album")).put("coverId", t.optString("coverId")))
        }
        val needed = tracks.filter { fileFor(it.id)?.length() != it.size }.sumOf { it.size }
        if (needed + 50L * 1024 * 1024 > freeBytes()) throw IOException("Espace insuffisant")
        synchronized(lock) {
            val m = readJson(metaFile); metaIn.forEach { m.put(it.first, it.second) }; writeJson(metaFile, m)
            val r = readJson(refsFile); r.put(playlistId, JSONArray(tracks.map { it.id })); writeJson(refsFile, r)
        }
        cancelled = false
        exec.execute { try { run(playlistId, tracks, autoplay) } catch (e: Exception) { /* signalé par la progression */ } }
    }

    private fun run(playlistId: String, tracks: List<Track>, autoplay: Boolean) {
        var done = 0; var failed = 0; var bytes = 0L; var last = 0L
        for (t in tracks) {
            if (cancelled) return
            if (ensure(t)) { done++; bytes += t.size } else failed++
            val now = System.currentTimeMillis()
            if (now - last >= 1000) {
                last = now
                report(JSONObject().put("type", "download.progress").put("playlistId", playlistId).put("done", done).put("total", tracks.size).put("bytes", bytes).put("failed", failed))
            }
        }
        sweep()
        report(JSONObject().put("type", "download.progress").put("playlistId", playlistId).put("done", done).put("total", tracks.size).put("bytes", bytes).put("failed", failed))
        if (failed < tracks.size) onFinished(playlistId, tracks.map { it.id }, autoplay)
    }

    private fun ensure(t: Track): Boolean {
        val finalFile = File(dir, "${t.id}.${t.suffix}")
        if (finalFile.exists() && finalFile.length() == t.size) return true
        val part = File(dir, "${t.id}.${t.suffix}.part")
        repeat(3) {
            if (cancelled) return false
            try {
                val link = links.request("download", listOf(t.id))[t.id] ?: return false
                var offset = part.length()
                if (offset > t.size) { part.delete(); offset = 0 }
                val rb = Request.Builder().url(link.url)
                if (offset > 0) rb.header("Range", "bytes=$offset-")
                Api.http.newCall(rb.build()).execute().use { r ->
                    when (r.code) {
                        200 -> offset = 0
                        206 -> {}
                        416 -> { if (offset != t.size) { part.delete() }; return@use }
                        else -> throw IOException("HTTP ${r.code}")
                    }
                    val body = r.body ?: throw IOException("réponse vide")
                    FileOutputStream(part, offset > 0).use { out ->
                        body.byteStream().use { input ->
                            val buf = ByteArray(64 * 1024)
                            while (true) {
                                if (cancelled) return false
                                val n = input.read(buf)
                                if (n < 0) break
                                out.write(buf, 0, n)
                            }
                        }
                    }
                }
                if (part.exists() && part.length() == t.size) {
                    if (sha256(part) == t.sha256) {
                        return part.renameTo(finalFile)
                    }
                    part.delete()   // empreinte différente : jamais lu
                    return false
                }
            } catch (e: IOException) {
                // nouvelle tentative : le .part est conservé pour la reprise
            }
        }
        return false
    }

    private fun sha256(f: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { i ->
            val buf = ByteArray(64 * 1024)
            while (true) { val n = i.read(buf); if (n < 0) break; md.update(buf, 0, n) }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /** Supprime les pistes qu'aucune playlist locale ne référence plus. */
    private fun sweep() {
        val keep = HashSet<String>()
        synchronized(lock) {
            val r = readJson(refsFile)
            for (k in r.keys()) { val a = r.getJSONArray(k); for (i in 0 until a.length()) keep.add(a.getString(i)) }
        }
        dir.listFiles()?.forEach { if (it.name.substringBefore('.') !in keep) it.delete() }
    }

    fun purge(playlistId: String?) {
        if (playlistId == null) { purgeAll(); return }
        synchronized(lock) { val r = readJson(refsFile); r.remove(playlistId); writeJson(refsFile, r) }
        sweep()
    }

    fun purgeAll() {
        cancelled = true
        dir.listFiles()?.forEach { it.delete() }
        refsFile.delete(); metaFile.delete()
    }

    fun shutdown() { cancelled = true; exec.shutdownNow() }
}
