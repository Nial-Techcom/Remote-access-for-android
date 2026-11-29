package fr.nial.client

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Vérifie le client contre les vecteurs de test partagés avec le serveur (docs/protocole/vecteurs.json). */
class ProtocolTest {
    private val vectors = JSONObject(javaClass.classLoader!!.getResourceAsStream("vecteurs.json")!!.bufferedReader().readText())
    private val cmd = vectors.getJSONObject("commande")
    private val key = cmd.getString("serverPublicKeySpkiB64")
    private val env = Envelope.parse(cmd.getJSONObject("enveloppe"))

    @Test fun chaineDeSignatureIdentiqueAuServeur() {
        assertEquals(cmd.getString("signingString"), Protocol.signingString(env))
        assertEquals(cmd.getString("payloadSha256"), Protocol.sha256Hex(env.payload.toByteArray()))
    }

    @Test fun signatureValideAcceptee() = assertTrue(Protocol.verifyEnvelope(env, key))

    @Test fun chargeFalsifieeRefusee() = assertFalse(Protocol.verifyEnvelope(env.copy(payload = "{\"level\":1}"), key))

    @Test fun typeFalsifieRefuse() = assertFalse(Protocol.verifyEnvelope(env.copy(type = "playback.pause"), key))

    @Test fun sequenceFalsifieeRefusee() = assertFalse(Protocol.verifyEnvelope(env.copy(seq = 8), key))

    @Test fun autreAppareilRefuse() = assertFalse(Protocol.verifyEnvelope(env.copy(deviceId = "autre"), key))

    @Test fun mauvaiseCleRefusee() {
        val other = "MCowBQYDK2VwAyEAGb9ECWmEzf6FQbrBZ9w7lshQhqowtrbLDFw4rXAxZuE="
        assertFalse(Protocol.verifyEnvelope(env, other))
    }

    @Test fun signatureTronqueeOuMalformeRefusee() {
        assertFalse(Protocol.verifyEnvelope(env.copy(sig = "AAAA"), key))
        assertFalse(Protocol.verifyEnvelope(env.copy(sig = "%%%"), key))
    }

    @Test fun chaineDAuthentification() {
        val a = vectors.getJSONObject("authentificationAppareil")
        assertEquals(a.getString("signingString"), Protocol.authString(a.getString("deviceId"), a.getString("nonce"), a.getLong("ts")))
    }
}
