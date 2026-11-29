package fr.nial.client

import org.json.JSONObject
import java.io.IOException
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

class Link(val url: String, val expiresAt: Long)

/**
 * Demande de liens signés au serveur par la WebSocket (links.request / links.response).
 * Les liens sont des jetons porteurs : jamais journalisés, jamais gardés au-delà de leur expiration.
 */
class LinkClient(private val send: (JSONObject) -> Boolean) {
    private val pending = ConcurrentHashMap<String, CompletableFuture<JSONObject>>()
    private val cache = ConcurrentHashMap<String, Link>()

    fun onResponse(msg: JSONObject) {
        val f = pending.remove(msg.optString("reqId")) ?: return
        f.complete(msg.optJSONObject("links") ?: JSONObject())
    }

    /** Appelé à la déconnexion : les demandes en attente échouent tout de suite. */
    fun failAll() {
        pending.values.forEach { it.completeExceptionally(IOException("Connexion au serveur perdue")) }
        pending.clear()
    }

    fun request(kind: String, ids: List<String>): Map<String, Link?> {
        require(ids.isNotEmpty() && ids.size <= 50)
        val reqId = UUID.randomUUID().toString()
        val fut = CompletableFuture<JSONObject>()
        pending[reqId] = fut
        val ok = send(JSONObject().put("type", "links.request").put("reqId", reqId).put("kind", kind).put("ids", org.json.JSONArray(ids)))
        if (!ok) { pending.remove(reqId); throw IOException("Pas de connexion au serveur") }
        val links = try {
            fut.get(10, TimeUnit.SECONDS)
        } catch (e: Exception) {
            pending.remove(reqId)
            throw IOException("Pas de réponse du serveur pour les liens")
        }
        val out = HashMap<String, Link?>()
        for (id in ids) {
            val o = links.optJSONObject(id)
            out[id] = if (o == null) null else Link(o.getString("url"), o.getLong("expiresAt"))
        }
        return out
    }

    /** Lien de flux, en cache jusqu'à 60 s avant son expiration. */
    fun stream(id: String): Link {
        val now = System.currentTimeMillis()
        val key = "stream:$id"
        cache[key]?.let { if (it.expiresAt - 60_000 > now) return it }
        val l = request("stream", listOf(id))[id] ?: throw IOException("Piste non autorisée pour cet appareil")
        cache[key] = l
        return l
    }

    fun clearCache() = cache.clear()
}
