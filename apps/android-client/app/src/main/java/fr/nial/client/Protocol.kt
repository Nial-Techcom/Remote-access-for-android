package fr.nial.client

import java.util.Base64
import org.bouncycastle.crypto.params.Ed25519PublicKeyParameters
import org.bouncycastle.crypto.signers.Ed25519Signer
import org.json.JSONObject
import java.security.MessageDigest

/** Enveloppe de commande signée par le serveur (voir docs/protocole/README.md §3). */
data class Envelope(
    val v: Int, val id: String, val type: String, val deviceId: String,
    val ts: Long, val exp: Long, val seq: Long, val nonce: String, val payload: String, val sig: String,
) {
    companion object {
        fun parse(o: JSONObject): Envelope = Envelope(
            o.getInt("v"), o.getString("id"), o.getString("type"), o.getString("deviceId"),
            o.getLong("ts"), o.getLong("exp"), o.getLong("seq"), o.getString("nonce"),
            o.getString("payload"), o.getString("sig"),
        )
    }
}

object Protocol {
    const val VERSION = 1

    fun sha256Hex(data: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }

    fun signingString(e: Envelope): String =
        listOf("nial-cmd", e.v, e.id, e.type, e.deviceId, e.ts, e.exp, e.seq, e.nonce, sha256Hex(e.payload.toByteArray(Charsets.UTF_8)))
            .joinToString("|")

    fun authString(deviceId: String, nonce: String, ts: Long): String = "nial-auth|1|$deviceId|$nonce|$ts"

    /**
     * Vérifie une signature Ed25519 avec la clé du serveur (SPKI DER base64, 44 octets : 12 d'en-tête + 32 de clé).
     * BouncyCastle est utilisé car Ed25519 n'est disponible dans la plateforme qu'à partir d'Android 13.
     */
    fun verifyServerSignature(serverKeySpkiB64: String, message: ByteArray, sigB64: String): Boolean = try {
        val spki = Base64.getMimeDecoder().decode(serverKeySpkiB64)
        val sig = Base64.getMimeDecoder().decode(sigB64)
        if (spki.size != 44 || sig.size != 64) false else {
            val signer = Ed25519Signer()
            signer.init(false, Ed25519PublicKeyParameters(spki, 12))
            signer.update(message, 0, message.size)
            signer.verifySignature(sig)
        }
    } catch (e: Exception) {
        false
    }

    fun verifyEnvelope(e: Envelope, serverKeySpkiB64: String): Boolean =
        verifyServerSignature(serverKeySpkiB64, signingString(e).toByteArray(Charsets.UTF_8), e.sig)
}
