# NIAL CONTROL — contexte pour Claude Code

Plateforme auto-hébergée pour piloter plusieurs téléphones depuis un téléphone/PC principal : serveur central + app **Client** (téléphone piloté) + app **Controller** (pilote) + Navidrome (musique, API Subsonic). Lecture streaming / hors ligne / hybride, affichage de la sortie audio (Bluetooth en lecture seule).
Dépôt : `Nial-Techcom/Remote-access-for-android`. Langue des échanges et de la doc : **français**.

## Règles de travail (Nino)
- Réponses courtes, claires ; dire ce qui a été modifié, sans détailler sauf demande. Une étape à la fois, avec test.
- Préférer stable et qui marche à riche mais cassé.
- Sécurité dès le départ ; ne jamais contourner la sécurité Android/iOS.
- Commandes serveur : **en root, sans `sudo`** (conteneur LXC Proxmox).
- Push GitHub : via Desktop Commander sur l'appareil `github-pull-ia` (clone dans `/root/nial-control-work`).

## Structure
| Chemin | Contenu |
|---|---|
| `server/` | Node 22, TypeScript, Fastify 5, `node:sqlite`, argon2id, zod, ws, vitest. Page web d'admin (`/`). |
| `apps/android-client/` | Client Android (Kotlin, Media3, OkHttp). |
| `apps/ios-client/` | Client iOS (Swift, XcodeGen). |
| `apps/controller/` | Controller Flutter 3.27.4 : Android, iOS, Windows (.exe Inno Setup), Linux (.deb). Couleurs dans `lib/theme.dart` (reprises dans `server/src/ui.ts`), composants communs dans `lib/widgets.dart`. Dossiers de plateforme générés en CI par `tool/prepare-platform.sh`. |
| `scripts/` | `install.sh`, `update.sh`, `setup.sh` (assistant interactif, ufw, `--verbose`), `package-release.sh`, `test-update-cycle.sh` (36 contrôles), `enable-web-update.sh` / `web-update.sh` (bouton de mise à jour de la page web). |
| `deploy/` | `nial.env.example`, unités systemd, Caddyfile. |
| `docs/` | `protocole/` (protocole v1 + `vecteurs.json`), `releases/`, `audit/`, `TEST-APPAREILS.md`, `apps/INSTALLATION-APPS.md`. |
| `INSTALLATION.md`, `UPDATE.md`, `CHANGELOG.md`, `SECURITY.md` | Docs à tenir à jour à chaque version. |

## Mises à jour et e-mails
- `server/src/updates.ts` interroge le serveur de licences (`https://lcsinfra.nial-tech.com`, dépôt privé `Nial-Techcom/Nial-Infra-licence`, `src/control.ts`), qui lit la release **Latest** sur GitHub et envoie les e-mails.
- Serveur mail : `config/mail.env` du dépôt de licences, mot de passe dans `data/smtp.password` sur ce serveur (jamais dans Git). Voir son `docs/MAIL.md`.

## Commandes
- Serveur : `cd server && npm ci && npm run typecheck && npm run lint && npm test` (92 tests) ; `npm audit --omit=dev --audit-level=high` doit être propre (la CI l'exige).
- Scripts : `shellcheck scripts/*.sh` ; `bash scripts/test-update-cycle.sh`.
- Controller : `cd apps/controller && tool/prepare-platform.sh <android|ios|linux|windows> && flutter pub get && flutter test`.
- Les apps se compilent **uniquement en CI GitHub Actions** (pas de SDK en local).

## CI / Release
- Workflows : `ci.yml` (server, scripts, gitleaks), `android.yml`, `controller.yml` (android, ios, linux, windows), `ios.yml`, `release.yml`.
- `scripts/ci-report.sh` pousse la fin des journaux sur la branche **`ci-report`** (`reports/<nom>.txt`) : lire cette branche pour diagnostiquer sans accès à l'API Actions.
- Release : Actions → **Release** → Run workflow, branche `main`, tag `vX.Y.Z` (les tags poussés ne déclenchent pas, lancement manuel). Fichiers : `NIAL-Client-Android|iOS-vX.apk|ipa`, `NIAL-Controller-Android|iOS|Windows|Linux-vX.*`, archive serveur, `nial-setup.sh`, `SHA256SUMS`.
- Ne jamais republier une version existante : `update.sh` refuse la même version → incrémenter (`server/package.json`, `INSTALLATION.md`, `CHANGELOG.md`, `docs/releases/vX.Y.Z/`).
- `server/src/clientVersions.ts` : dernières versions Client (Android 0.4.0, iOS 0.8.0) — à mettre à jour à chaque release d'un Client (sert à l'avertissement « Client pas à jour » du Controller).

## Déploiement de Nino
- CT Debian 13 (`192.168.1.129`), service systemd `nial-control`, utilisateur `nial`, `/opt/nial-control` (releases + `current`), config `/etc/nial-control/nial.env`, données `/var/lib/nial-control`. Version en service : 0.1.4.
- Navidrome : `192.168.1.104:4533`, compte dédié `nial-service` (mot de passe dans `/etc/nial-control/navidrome.pass`, jamais dans Git).
- Domaine `nial-control.nial-tech.com` (Cloudflare → Zoraxy `192.168.1.100` → CT). Le 521 Cloudflare n'était pas réglé (port 443, règle Zoraxy, DNS).
- Mise à jour : `/opt/nial-control/current/scripts/update.sh --check` puis `--version X.Y.Z`.

## Pièges connus
- `HOST` = IP du CT (jamais `0.0.0.0` en LXC sans IPv6 : `uv_interface_addresses` errno 97) et jamais une URL.
- `TRUSTED_PROXIES` : IP/CIDR valides (≤ /16), sinon le service plante au démarrage.
- `http://` accepté seulement pour les adresses locales (`ALLOW_LAN_HTTP=1` côté serveur ; contrôle dans chaque app).
- Tags et pushs Git passent parfois mal par le proxy de session cloud ; gitleaks : faux positifs listés dans `.gitleaks.toml`.
- Windows : Git Bash transforme `/DNom=…` → `MSYS2_ARG_CONV_EXCL='*'` dans la CI.

## État et reste à faire
- Interface refaite (Controller et page web), comptes et journal dans la page web : publié en 0.1.5.
- Recherche de mises à jour, alertes par e-mail, bouton de mise à jour : publié en 0.1.6.
- Fait : serveur (auth, appareils, protocole signé Ed25519, liens de flux, relais, UI web), Clients Android/iOS, Controller 4 plateformes, install/update/rollback, `setup.sh`, audit serveur corrigé.
- À faire : régler le domaine public (Cloudflare 521) ; tests sur de vrais appareils (`docs/TEST-APPAREILS.md`, aucun fait) ; **partage/contrôle d'écran** (étape 9) ; changement de sortie Bluetooth à distance ; signature des apps (Android en clé debug, iOS non signé) ; audit de sécurité des apps (MobSF, manifeste) ; critères v1.0.0 ; outils d'audit indépendants (OSV, Semgrep/CodeQL, ZAP, testssl, nmap).
