# Changelog

Format : [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/), versionnage [SemVer](https://semver.org/lang/fr/).

## [Non publie]

## [0.1.3] - 2026-11-30
### Ajoute
- Page web d'administration minimale sur `/` : état de l'API (en ligne / injoignable), connexion administrateur, état du serveur (version, Navidrome), création de codes d'association, liste des appareils avec validation et révocation. Aucune ressource externe, politique CSP stricte, jetons gardés en mémoire seulement.

## [0.1.2] - 2026-11-29
### Corrige
- Installation : `/opt/nial-control` et Node.js n'etaient pas lisibles par l'utilisateur de service (« Permission denied », le service bouclait en erreur). Corrige dans `install.sh` et `update.sh`, avec un controle dans le test d'installation.
- Publication : `package-release.sh` echouait avec un dossier de sortie relatif.
### Ajoute
- `TRUSTED_PROXIES` : declarer un reverse proxy situe sur une autre machine (Zoraxy, Nginx Proxy Manager…). Les plages trop larges (0.0.0.0/0…) sont refusees.
- Journal de diagnostic affiche dans les clients Android et iOS.

## [0.1.1] - 2026-11-28
Premiere version publiee du serveur. Elle integre les corrections de l'audit de securite
([rapport](docs/audit/2026-11-28-audit-v0.1.1.md)). La version 0.1.0 n'a jamais ete publiee.
### Securite
- NC-002 (elevee) : les connexions temps reel d'un Controller sont coupees des que sa session est revoquee,
  que l'utilisateur est desactive/supprime ou change de mot de passe ; le role est relu a chaque ordre
  (un administrateur retrograde perdait ses droits seulement a la reconnexion).
- NC-001 : adresse IP du client non falsifiable derriere un reverse proxy (seul le proxy local est de confiance).
- NC-003 : les liens de flux signes ne sont plus ecrits dans les journaux.
- NC-004 : file de commandes plafonnee a 200 par appareil ; purge des sessions, codes et commandes perimes.
- NC-005 : delais de reception des requetes (15 s en-tetes, 30 s requete).
- NC-006 : fichiers crees en 0600 et dossiers en 0700 quelle que soit la configuration du service.
- NC-007 : chemin de sauvegarde lie en parametre SQL au lieu d'etre concatene.
### Ajoute
- Applications en prévision (non testées sur appareils réels, voir `docs/apps/INSTALLATION-APPS.md`) : Client Android (Kotlin, Media3), Controller Flutter, Client iOS (Swift). Compilées et testées par GitHub Actions ; publiées avec sommes SHA-256 et attestation de provenance. Partage d'écran non implémenté.
- Refus de demarrer sur une base plus recente que le serveur (protege les retours arriere).
- Sauvegarde chiffree (gpg, AES-256) et restauration chiffree testees.
- ESLint avec analyse de securite, 78 tests dont 20 tests de securite, test de bout en bout
  installation / mise a jour / retour arriere (28 verifications), configuration gitleaks.

## [0.1.0] - 2026-11-13 (interne, non publiee)
### Ajoute
- Serveur central (Fastify + SQLite) : comptes (Argon2id), sessions a jeton rotatif, roles admin/utilisateur.
- Association d'appareils par code a usage unique et cle ECDSA P-256 ; revocation immediate.
- Commandes signees (Ed25519) avec numero de sequence, nonce et expiration ; file pour appareils hors ligne.
- Canal temps reel WebSocket (appareils et Controller), etat des appareils, sortie audio, progression.
- Integration Navidrome (API Subsonic) : bibliotheque, recherche, pochettes, playlists ; identifiants jamais exposes.
- Liens de flux signes (HMAC), passerelle de flux autonome et relais optionnel.
- Manifestes de telechargement avec SHA-256, mode hybride.
- Journal d'audit, CLI d'administration, sauvegarde SQLite.
- Scripts `install.sh`, `update.sh` (retour arriere automatique), `backup.sh`, `restore.sh`.
