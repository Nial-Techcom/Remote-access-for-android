package fr.nial.client

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/** Clé ECDSA P-256 de l'appareil, non exportable (Android Keystore). */
object DeviceKey {
    private const val ALIAS = "nial-device-key"

    private fun ks(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    /** Retourne la clé publique au format SPKI DER (la création a lieu si elle n'existe pas). */
    fun publicKeySpki(): ByteArray {
        val store = ks()
        if (!store.containsAlias(ALIAS)) {
            val gen = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
            gen.initialize(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setDigests(KeyProperties.DIGEST_SHA256)
                    .build(),
            )
            gen.generateKeyPair()
        }
        return ks().getCertificate(ALIAS).publicKey.encoded
    }

    /** Signature ECDSA SHA-256 encodée en DER (format attendu par le serveur). */
    fun sign(data: ByteArray): ByteArray {
        val key = ks().getKey(ALIAS, null) as PrivateKey
        val s = Signature.getInstance("SHA256withECDSA")
        s.initSign(key)
        s.update(data)
        return s.sign()
    }

    fun delete() {
        val store = ks()
        if (store.containsAlias(ALIAS)) store.deleteEntry(ALIAS)
    }
}
