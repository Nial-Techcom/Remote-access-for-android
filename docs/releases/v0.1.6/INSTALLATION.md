# Installation — version 0.1.6

Recherche de mises à jour, alertes par e-mail et bouton « Mettre à jour maintenant » dans la page web. Détail des changements : [`CHANGELOG.md`](../../../CHANGELOG.md).

## Mettre à jour le serveur depuis la 0.1.5 ou avant

En root, dans le conteneur :

```bash
NIAL_REPO=Nial-Techcom/Remote-access-for-android /opt/nial-control/current/scripts/update.sh --version 0.1.6
/opt/nial-control/current/scripts/enable-web-update.sh     # active le bouton de la page web, une seule fois
```

`NIAL_REPO` est nécessaire cette fois seulement : les versions précédentes utilisent l'ancien nom du dépôt. Retour arrière : `update.sh --rollback` (voir [`UPDATE.md`](../../../UPDATE.md)).

Ensuite, page web du serveur, onglet **Paramètres** : activez l'alerte par e-mail, puis ouvrez le lien de confirmation reçu.

Nouvelle installation : [`INSTALLATION.md`](../../../INSTALLATION.md).

## Applications

| Application | Version | À faire |
|---|---|---|
| Controller (Android, iOS, Windows, Linux) | 0.7.0 | Installer la nouvelle version (menu « Mise à jour du serveur ») |
| Client Android | 0.4.0 | Inchangé, ne pas réinstaller |
| Client iOS | 0.8.0 | Inchangé, ne pas réinstaller |

Sur Android, si l'installation du Controller est refusée (« conflit avec un package »), désinstallez l'ancien Controller puis installez le nouveau.

## Spécifique à cette version

| Point | Valeur |
|---|---|
| Node.js | 22.23.4 |
| Schéma de base | 1 (aucune migration) |
| Protocole temps réel | 1 (inchangé : compatible avec les Clients déjà installés) |
| Configuration | `UPDATE_SERVER_URL` (facultatif ; vide pour désactiver la recherche de mises à jour) |

## Limites connues

- Applications non testées sur de vrais appareils : suivre [`TEST-APPAREILS.md`](../../TEST-APPAREILS.md).
- Le bouton de mise à jour n'a pas encore été essayé sur un serveur avec systemd ; la commande `update.sh` reste disponible.
