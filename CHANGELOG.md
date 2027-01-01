# Changelog

Format : [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/), versionnage [SemVer](https://semver.org/lang/fr/).

## [Non publie]
### Ajoute
- Etat de la liaison avec le serveur de licences (page web), contacte toutes les 5 minutes.
- **Maintenance automatique apres 72 h sans contact avec le serveur de licences**, y compris en auto-heberge : pilotage et lecture en flux bloques, reprise automatique au retour. Connexion, Parametres et mises a jour restent accessibles. `UPDATE_SERVER_URL` vide revient a ne jamais le contacter.
- Popup des messages publies par le serveur principal (page web et Controller).
### Corrige
- Derriere Cloudflare, les pannes d'un service externe (mises a jour, Navidrome) affichaient « Erreur 502 » sans explication : la raison est maintenant visible.

## [0.1.6] - 2027-01-01
### Ajoute
- Recherche de mises a jour (deux fois par jour, ou a la demande de tout utilisateur depuis la page web et le Controller), par le serveur NIAL (`UPDATE_SERVER_URL`, vide pour desactiver).
- Alerte par e-mail a l'administrateur quand une version est disponible : a activer dans Parametres, avec confirmation de l'adresse et desinscription en un clic.
- Page web : bouton « Mettre a jour maintenant ». Actif d'office sur une nouvelle installation ; sur un serveur existant, lancer une fois `scripts/enable-web-update.sh` en root.
- `update.sh --only-newer` : refuse une version plus ancienne.
### Securite
- Les scripts de mise a jour utilisaient l'ancien nom du depot (`Flunch4456/...`), qui ne marchait que par redirection GitHub : ils pointent sur `Nial-Techcom/...`.
- Les fichiers du serveur installes dans `/opt/nial-control` appartiennent a root : le service ne peut plus etre le proprietaire de son propre code.
### Corrige
- Sans systemd, le serveur relance par `update.sh` gardait le verrou de mise a jour (« deja en cours »).

## [0.1.5] - 2027-01-01
### Securite
- Mise a jour de `ws` (8.23.4) : quatre failles de deni de service dans les WebSocket (GHSA-rx28-c24h-x234, GHSA-w7p6-25gg-jppr, GHSA-8862-65x6-997w, GHSA-25qv-j4h4-x525). Le serveur est concerne : mise a jour conseillee.
### Modifie
- Controller : nouvelle interface (telephone et ordinateur) : cartes avec pochette et lecture/pause directe, page de lecture avec grande pochette et position qui avance, bibliotheque en grille.
- Page web d'administration : nouvelle presentation, memes couleurs que le Controller.
### Corrige
- Controller : les erreurs de validation et de revocation d'un appareil sont affichees ; un telephone hors ligne n'est plus propose pour la lecture (l'ordre expirait sans rien dire).
- Controller : « Supprimer les telechargements » etait inaccessible, car l'autorisation ne pouvait pas etre donnee.
### Ajoute
- Controller : lecture d'un album ou d'un titre (en flux), lecture a partir d'un morceau, artistes dans la recherche, renommage d'un telephone, autorisations par telephone (administrateur).
- Page web : gestion des comptes, journal d'audit, renommage d'un telephone, formulaire « Mot de passe oublie » pour utiliser un jeton de reinitialisation.
- `scripts/setup.sh` (joint aux releases sous le nom `nial-setup.sh`) : assistant interactif qui pose les questions, écrit la configuration, installe, crée l'administrateur et vérifie le démarrage. Option `--verbose`, et pare-feu ufw facultatif (entrant fermé sauf serveur et SSH depuis le réseau local, sortant libre, retour automatique sans confirmation).
### Documentation
- INSTALLATION.md : exemple complet (Clients en local, Controllers par le domaine) et pièges connus (`HOST=0.0.0.0` dans un LXC sans IPv6, `TRUSTED_PROXIES` invalide).

## [0.1.4] - 2026-12-01
### Ajoute
- `ALLOW_LAN_HTTP=1` : accepte un `PUBLIC_URL` en `http://` en production, seulement pour une adresse locale (192.168.x.x, 10.x, 172.16-31.x, .local). Les apps Client et Controller acceptent aussi `http://` pour ces adresses uniquement.
- `GET /api/client-versions` et avertissement du Controller au lancement quand un Client n'est pas à jour.
- Controller pour iPhone (IPA non signée), Windows (installateur .exe) et Debian/Ubuntu (.deb).
### Securite
- Mise à jour de `cross-spawn` (avis critique GHSA-ghv9-86vm-4v8m).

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
