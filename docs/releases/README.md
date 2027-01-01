# Versions et notes d'installation

Chaque version publiée a sa fiche d'installation. Les versions `0.x` sont des **préversions** : le protocole et la base peuvent évoluer entre deux versions mineures (indiqué dans chaque fiche).

| Version | Contenu | Statut | Fiche |
|---|---|---|---|
| 0.1.6 | Recherche de mises à jour, alertes par e-mail, mise à jour depuis la page web | Préversion | [v0.1.6](v0.1.6/INSTALLATION.md) |
| 0.1.5 | Corrige `ws` (déni de service), nouvelle interface du Controller et de la page web, comptes et journal dans la page web | Préversion | [v0.1.5](v0.1.5/INSTALLATION.md) |
| 0.1.4 | `ALLOW_LAN_HTTP` (http sur réseau local), avertissement des Clients pas à jour, Controller iPhone/Windows/Linux | Préversion | [v0.1.4](v0.1.4/INSTALLATION.md) |
| 0.1.3 | Page web d'administration minimale (`/`) : état de l'API, appareils, codes d'association | Préversion | [v0.1.3](v0.1.3/INSTALLATION.md) |
| 0.1.2 | Corrige l'installation (droits du service), ajoute `TRUSTED_PROXIES` (proxy sur une autre machine, ex. Zoraxy) et le journal de diagnostic des applications | Préversion | [v0.1.2](v0.1.2/INSTALLATION.md) |
| 0.1.1 | Serveur central (comptes, appareils, temps réel, Navidrome, flux signés, téléchargements) + corrections de l'audit | Préversion | [v0.1.1](v0.1.1/INSTALLATION.md) |
| 0.1.0 | Version interne, **jamais publiée** (remplacée par la 0.1.1 avant publication) | Retirée | — |

Procédure générale : [`INSTALLATION.md`](../../INSTALLATION.md) · Mise à jour : [`UPDATE.md`](../../UPDATE.md) · Historique : [`CHANGELOG.md`](../../CHANGELOG.md)

## Règles de versionnage

- `MAJEUR.MINEUR.CORRECTIF` ([SemVer](https://semver.org/lang/fr/)). `CORRECTIF` : corrections sans changement de comportement ; `MINEUR` : fonctionnalités compatibles ; `MAJEUR` : changement incompatible.
- Suffixe `-rcN` : version candidate, publiée comme préversion GitHub, jamais proposée par `update.sh` sans `--allow-prerelease`.
- Chaque release GitHub contient `nial-control-server-X.Y.Z.tar.gz`, `SHA256SUMS` et, quand les applications existent pour cette version, les APK/IPA avec leurs sommes.
