# NIAL CONTROL

Plateforme personnelle auto-hébergée pour gérer plusieurs téléphones depuis un téléphone principal : commandes à distance, bibliothèque Navidrome, lecture en streaming ou hors ligne, sortie Bluetooth indépendante par téléphone, et, sur Android, visualisation et contrôle de l'écran avec consentement.

**État du projet : v0.1.1 (préversion). Serveur, déploiement, audit du serveur et trois applications (Client Android, Controller Flutter, Client iOS) sont écrits et compilent sur GitHub ; ils n'ont pas encore été testés sur de vrais appareils et le partage d'écran n'existe pas encore.**

- Applications : [docs/apps/INSTALLATION-APPS.md](docs/apps/INSTALLATION-APPS.md) · Installation du serveur : [INSTALLATION.md](INSTALLATION.md) · Mise à jour : [UPDATE.md](UPDATE.md) · Sécurité : [SECURITY.md](SECURITY.md) · Historique : [CHANGELOG.md](CHANGELOG.md)
- Protocole : [docs/protocole/](docs/protocole/README.md) · Audit : [docs/audit/2026-11-28-audit-v0.1.1.md](docs/audit/2026-11-28-audit-v0.1.1.md)
- Ne pas exposer sur Internet avant la v1.0.0 (voir les limites de l'audit).

## Composants

| Composant | Rôle |
|---|---|
| Serveur central | Comptes, appareils, commandes temps réel, métadonnées Navidrome, liens de flux signés, journaux |
| Client | Application des téléphones distants : lecteur, téléchargements, Bluetooth, capture d'écran (Android) |
| Controller | Application du téléphone principal : tableau de bord, lecteurs multiples, bibliothèque |

## Documentation de conception

1. [Faisabilité et limites Android / iOS](docs/01-faisabilite.md)
2. [Architecture et schémas](docs/02-architecture.md)
3. [Choix techniques](docs/03-technologies.md)
4. [Structure, complexité et plan par étapes](docs/04-structure-complexite-plan.md)
5. [Sécurité et audit avant publication](docs/05-securite-et-audit.md)

## Feuille de route

Le développement avance par étapes validées une à une (v0.1.0 à v1.0.0). Étapes 1, 2, 3, 6, 7 (côté serveur), 10 (partiel) et l'audit du serveur sont faits. Applications des étapes 4, 5, 8 écrites et compilées (non testées sur appareils). Restent : partage d'écran (étape 9), tests sur appareils réels, audit des applications et audit complet (v1.0.0).

## Principes

- Chaque étape est testée et validée avant la suivante.
- Aucun contournement des mécanismes de sécurité d'Android ou d'iOS.
- Aucune exposition sur Internet avant l'audit de sécurité.
