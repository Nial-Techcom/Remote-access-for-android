/**
 * Vecteurs de test du protocole (docs/protocole/vecteurs.json). Verifies avec du code INDEPENDANT du serveur
 * (node:crypto + la construction decrite dans la specification) : si ce test casse, la specification ou le
 * serveur ont diverge, et les applications ecrites d'apres la specification ne seraient plus compatibles.
 */
import { describe, expect, it } from 'vitest';
import { createHash, createPublicKey, verify } from 'node:crypto';
import { readFileSync } from 'node:fs';
import vec from '../../docs/protocole/vecteurs.json' with { type: 'json' };
import { deviceAuthString, envelopeSigningString } from '../src/protocol.js';
import { verifyDeviceSignature } from '../src/crypto.js';

describe('vecteurs du protocole', () => {
  const c = vec.commande;
  const e = c.enveloppe;

  it('chaine a signer d\'une commande : construction documentee == code du serveur', () => {
    const documented = ['nial-cmd', e.v, e.id, e.type, e.deviceId, e.ts, e.exp, e.seq, e.nonce, createHash('sha256').update(e.payload).digest('hex')].join('|');
    expect(documented).toBe(c.signingString);
    const { sig: _sig, ...rest } = e;
    expect(envelopeSigningString(rest as never, c.payloadSha256)).toBe(c.signingString);
    expect(createHash('sha256').update(e.payload).digest('hex')).toBe(c.payloadSha256);
  });

  it('la signature Ed25519 de la commande se verifie avec la cle publique documentee', () => {
    const key = createPublicKey({ key: Buffer.from(c.serverPublicKeySpkiB64, 'base64'), format: 'der', type: 'spki' });
    expect(verify(null, Buffer.from(c.signingString), key, Buffer.from(e.sig, 'base64'))).toBe(true);
    // altere : refuse
    expect(verify(null, Buffer.from(c.signingString.replace('|7|', '|8|')), key, Buffer.from(e.sig, 'base64'))).toBe(false);
  });

  it('defi d\'authentification de l\'appareil : chaine documentee == code du serveur, signature DER ECDSA acceptee', () => {
    const a = vec.authentificationAppareil;
    expect(`nial-auth|1|${a.deviceId}|${a.nonce}|${a.ts}`).toBe(a.signingString);
    expect(deviceAuthString(a.deviceId, a.nonce, a.ts)).toBe(a.signingString);
    expect(verifyDeviceSignature(a.devicePublicKeySpkiB64, a.signingString, a.signatureDerB64)).toBe(true);
    expect(verifyDeviceSignature(a.devicePublicKeySpkiB64, a.signingString + 'x', a.signatureDerB64)).toBe(false);
  });

  it('le fichier de vecteurs est present et marque comme cles de test', () => {
    expect(readFileSync(new URL('../../docs/protocole/vecteurs.json', import.meta.url), 'utf8')).toContain('TEST');
  });
});
