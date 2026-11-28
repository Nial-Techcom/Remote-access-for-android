# Protocole NIAL CONTROL — version 1

Spécification destinée à qui écrit un client (téléphone distant) ou un Controller. **La source de vérité est le code** : [`server/src/protocol.ts`](../../server/src/protocol.ts) (schémas des messages) et [`server/src/realtime.ts`](../../server/src/realtime.ts) (comportement). Le fichier [`vecteurs.json`](vecteurs.json) contient des vecteurs de test dont la validité est vérifiée automatiquement (`server/test/vectors.test.ts`) : si le code et ce document divergent, ce test échoue.

Toutes les URL sont en HTTPS / WSS. Les messages WebSocket sont du **JSON texte** (le binaire est refusé). Taille maximale d'un message : 64 Ko.

## 1. Cycle de vie d'un appareil

```
Controller (utilisateur connecté)         Serveur                         Téléphone
  POST /api/pairing/codes  ──────────▶  code à usage unique (10 min)
                                                                          génère une paire ECDSA P-256
                                                                          dans Keystore / Secure Enclave
                                          ◀── POST /api/pairing/register {code, publicKey, model, os}
                                          ──▶ {deviceId, serverPublicKey}   ← à ÉPINGLER (clé Ed25519 du serveur)
  POST /api/devices/{id}/approve  ─────▶  appareil « active »
                                          ◀── WebSocket /ws/device (voir §2)
```

- `publicKey` : clé publique ECDSA P-256 au format **SPKI DER, encodé en base64**. Toute autre courbe est refusée.
- `serverPublicKey` : clé publique Ed25519 du serveur, SPKI DER en base64. L'appareil la conserve : c'est sa seule façon de vérifier que les commandes viennent bien du serveur. **Si la clé du serveur change (restauration sans `server-signing.key`), tous les appareils doivent être ré-associés.**
- Un code d'association est à usage unique. Après `register`, la validation doit avoir lieu dans les **10 minutes** (sinon `410` et l'appareil est supprimé) ; les demandes jamais validées sont de toute façon purgées après 24 h.
- Un appareil `pending` peut ouvrir la WebSocket mais ne reçoit rien tant qu'il n'est pas validé.

## 2. WebSocket appareil — `/ws/device`

1. Le serveur envoie `{"type":"hello","nonce":"<base64url>","v":1}`.
2. L'appareil répond dans les **8 s** : `{"type":"auth","deviceId":"…","ts":<ms epoch>,"sig":"<base64>"}`.
   - `sig` = signature **ECDSA P-256 / SHA-256, encodée en DER**, base64, de la chaîne `nial-auth|1|<deviceId>|<nonce>|<ts>`.
   - `ts` doit être à moins de 2 minutes de l'heure du serveur.
   - Le nonce est propre à la connexion : une authentification capturée ne peut pas être rejouée.
3. Le serveur répond `{"type":"ready","serverTime":…}` (appareil actif) ou `{"type":"pairing.pending",…}`. Un échec ferme la connexion avec le code **4401**.
4. Ensuite, `pairing.approved` signale la validation. À chaque connexion (et à la validation) le serveur renvoie les commandes non expirées et non acquittées, **dans l'ordre des numéros de séquence**.

Une seule connexion par appareil : une nouvelle connexion ferme l'ancienne (code 4000).

### Codes de fermeture

| Code | Sens | Action du client |
|---|---|---|
| 4001 | Appareil révoqué | **Effacer les données et la clé, ne pas se reconnecter** |
| 4401 | Authentification échouée / expirée | Vérifier l'heure du téléphone, sinon ré-associer |
| 4429 | Trop de messages (60 par 10 s) | Ralentir, reconnexion avec délai |
| 4000 | Remplacée par une autre connexion | Ne pas reboucler immédiatement |
| 1007 / 1003 | JSON invalide / binaire | Corriger le client |
| 1013 | Consommateur trop lent | Reconnexion |
| 1001 | Arrêt du serveur | Reconnexion avec délai exponentiel |

Reconnexion : délai exponentiel avec gigue (par exemple 1 s → 60 s), remise à zéro après une connexion `ready`. Dès `ready`, envoyer un message `state` complet.

### Messages appareil → serveur

| `type` | Champs | Remarque |
|---|---|---|
| `state` | `state` (voir `deviceStateSchema`) | Fusionné avec l'état précédent. Batterie, réseau, lecture (statut, mode, piste, position, volume, source `stream`/`local`), **sortie audio** (`name`, `type` : `speaker`/`bluetooth`/`wired`/`other`), stockage, `screenSharing`, `appVersion` |
| `ack` | `commandId`, `status` : `received`/`done`/`error`, `error?` | Voir §3 : à renvoyer aussi pour une commande déjà traitée |
| `download.progress` | `playlistId`, `done`, `total`, `bytes?`, `failed?` | Relayé en temps réel aux Controllers autorisés |
| `links.request` | `reqId`, `kind` : `stream`/`download`/`cover`, `ids[]` (≤ 50) | Réponse `links.response` (§4) |
| `screen.signal` | `sessionId`, `kind` : `offer`/`answer`/`ice`, `data` | Signalisation WebRTC, seulement pour une session ouverte par un Controller |
| `ping` | — | Réponse `pong`. Le serveur envoie aussi des trames WebSocket `ping` toutes les 25 s et coupe après 70 s sans `pong` |

## 3. Commandes signées

Le serveur envoie `{"type":"command","command":<enveloppe>}` :

```json
{ "v":1, "id":"<uuid>", "type":"playback.volume", "deviceId":"<uuid>", "ts":1790000000000,
  "exp":1790000030000, "seq":7, "nonce":"<base64url>", "payload":"{\"level\":0.5}", "sig":"<base64>" }
```

`payload` est une **chaîne JSON** (pas un objet) : c'est cette chaîne exacte qui est signée.

**Signature** : Ed25519, base64, de la chaîne

```
nial-cmd|<v>|<id>|<type>|<deviceId>|<ts>|<exp>|<seq>|<nonce>|<sha256 hexadécimal minuscule de payload>
```

**Vérification obligatoire avant d'exécuter**, dans cet ordre ; au moindre échec la commande est ignorée :

1. `v` est supporté (1) ; `deviceId` est celui de l'appareil.
2. La signature est valide avec la clé épinglée à l'association.
3. `exp` n'est pas dépassé (tolérer une dérive d'horloge de quelques secondes).
4. `seq` est **strictement supérieur** au dernier `seq` traité, conservé de façon persistante. Sinon : c'est un rejeu ou un doublon — ne pas exécuter, **mais renvoyer `ack` `done`** pour que le serveur cesse de la renvoyer.
5. `payload` correspond au schéma du `type` (voir `COMMANDS` dans `protocol.ts`).

Puis envoyer `ack` `received`, exécuter, envoyer `ack` `done` (ou `error` avec un message court).

### Types de commandes

| `type` | Permission requise | Charge utile (résumé) |
|---|---|---|
| `playback.play` | `music.send` | `trackIds[]`, `startIndex`, `mode` (`stream`/`download`/`hybrid`), `playlistId?` |
| `playback.pause` `resume` `next` `prev` | `music.control` | — |
| `playback.seek` | `music.control` | `positionMs` |
| `playback.volume` | `music.control` | `level` 0–1 |
| `playback.mode` | `music.control` | `mode` |
| `download.manifest` | `music.send` | `playlistId`, `tracks[]` (`id`, `size`, `sha256`, `suffix`, métadonnées), `autoplay` |
| `download.purge` | `files.manage` | `playlistId?` (sinon tout) |
| `screen.start` `stop` `signal` | `screen.view` | `sessionId` (+ signalisation) |
| `input.gesture` | `screen.control` | `sessionId`, `kind` (`tap`/`swipe`/`back`/`home`/`recents`), coordonnées normalisées 0–1 |
| `device.revoked` | (serveur seul) | — Effacer les données locales et la clé, fermer |

Les permissions `screen.*` ne sont **jamais** accordées par défaut. Un client qui reçoit `screen.start` doit demander le consentement système, afficher une indication permanente, et refuser si l'utilisateur de l'appareil n'accepte pas.

## 4. Liens de flux et de téléchargement

Réponse à `links.request` : `{"type":"links.response","reqId":"…","links":{"<id>":{"url":"https://…/s/<jeton>","expiresAt":<ms>}|null}}`.

- `null` : piste non envoyée à cet appareil (flux et téléchargement ne sont donnés que pour les pistes reçues via `playback.play` ou `download.manifest`). `cover` est accordé pour tout identifiant valide.
- Durées de validité : flux 10 min, téléchargement 30 min, pochette 60 min. **Redemander un lien avant expiration** (un lecteur ne doit jamais mettre un lien en cache au-delà de `expiresAt`).
- Le lien est un jeton porteur : ne jamais le journaliser ni l'afficher.
- `GET` avec en-tête `Range: bytes=a-b` possible (reprise, recherche dans le morceau). Pochette : paramètre `?size=32..1200`.
- Maximum 4 transferts simultanés par appareil (429 au-delà).

## 5. Téléchargement hors ligne

1. Réception de `download.manifest`. Calculer l'espace nécessaire (`somme des size`) et refuser (`ack` `error`) s'il manque de la place.
2. Pour chaque piste absente (identifiée par `id` + `sha256`) : demander un lien `download`, télécharger vers un fichier `<id>.part` (reprise par `Range` si le fichier existe), **vérifier le SHA-256**, puis renommer atomiquement. Une empreinte qui ne correspond pas : supprimer le `.part`, compter un échec, ne jamais lire le fichier.
3. Envoyer `download.progress` (au plus 1 fois par seconde).
4. Supprimer les pistes qu'aucune playlist locale ne référence plus.
5. Mode `hybrid` : lire le fichier local s'il existe, sinon le flux ; basculer sur le local en cas de coupure.

Le fichier téléchargé est l'**original** (pas de transcodage) : son SHA-256 est celui du manifeste.

## 6. WebSocket Controller — `/ws/controller`

1. Premier message : `{"type":"auth","token":"<jeton d'accès>"}` (jamais dans l'URL). Délai : 8 s. Échec : fermeture 4401.
2. Réponse : `{"type":"ready","user":{…},"devices":[{…,"online":bool,"state":{…}}]}`.
3. Ordres : `{"type":"command","reqId":"…","deviceId":"…","cmd":"playback.pause","payload":{…}}` → `{"type":"command.result","reqId":"…","ok":true,"commandId":"…"}` ou `{"ok":false,"status":403,"error":"…"}`.
4. Événements : `device.online`, `device.offline`, `device.state`, `device.revoked`, `command.update` (`status` : `received`/`done`/`error`), `download.progress`, `screen.signal`.
5. La connexion est **coupée immédiatement** (4401) si la session est révoquée, le compte désactivé/supprimé, ou le mot de passe changé. Le rôle est relu à chaque ordre.
6. Le jeton d'accès dure 15 min mais la connexion reste valable tant que la **session** l'est : rafraîchir le jeton (`POST /api/auth/refresh`) pour les appels REST ; **le jeton de rafraîchissement change à chaque usage** (en rejouer un ancien révoque la session).

## 7. API REST (résumé)

Authentification : `Authorization: Bearer <jeton d'accès>`. Erreurs : `{"error":"…"}`. Limites : connexion 10/min, association 10/min, commandes 120/min.

| Domaine | Routes |
|---|---|
| Session | `POST /api/auth/login` `refresh` `logout` `password` `reset` · `GET /api/auth/me` `sessions` · `DELETE /api/auth/sessions/{id}` |
| Utilisateurs (admin) | `GET/POST /api/users` · `PATCH/DELETE /api/users/{id}` · `POST /api/users/{id}/reset-token` |
| Appareils | `POST /api/pairing/codes` `register` · `GET /api/devices` `{id}` `{id}/history` · `POST /api/devices/{id}/approve` `revoke` `commands` · `PATCH/DELETE /api/devices/{id}` · `PUT/DELETE /api/devices/{id}/grants/{userId}` (admin) |
| Musique | `GET /api/library/artists` `artists/{id}` `albums/{id}` `playlists` `playlists/{id}` `search?q=` `cover/{id}?size=` · `POST /api/devices/{id}/playlists/{playlistId}/send` `{mode, play?, startIndex?}` |
| Exploitation (admin) | `GET /api/status` `audit` · `GET /api/health` (public) |

## 8. Versionnage

`v` (enveloppe) et `hello.v` valent 1. Une évolution **compatible** ajoute des champs optionnels ou des types de commande (un client ignore ce qu'il ne connaît pas, **sauf s'il ne peut pas vérifier la signature**). Une évolution incompatible incrémente `v` ; le serveur et les applications annoncent alors la version minimale dans leur fiche de version.
