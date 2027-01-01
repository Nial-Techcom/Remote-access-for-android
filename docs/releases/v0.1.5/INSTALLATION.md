# Installation — version 0.1.5

**Mise à jour conseillée** : le serveur 0.1.4 utilise une version de `ws` qui contient des failles de déni de service. Détail des changements : [`CHANGELOG.md`](../../../CHANGELOG.md).

## Mettre à jour le serveur depuis la 0.1.4

En root, dans le conteneur :

```bash
/opt/nial-control/current/scripts/update.sh --version 0.1.5
curl -s http://<HOST>:8080/api/health      # {"status":"ok"} (HOST et PORT de nial.env)
```

La version est à indiquer : les `0.x` sont publiées en préversion, et `--check` ne cherche que les versions stables. Retour arrière : `update.sh --rollback` (voir [`UPDATE.md`](../../../UPDATE.md)).

Nouvelle installation : [`INSTALLATION.md`](../../../INSTALLATION.md).

## Applications

| Application | Version | À faire |
|---|---|---|
| Controller (Android, iOS, Windows, Linux) | 0.6.0 | Installer la nouvelle version |
| Client Android | 0.4.0 | Inchangé, ne pas réinstaller |
| Client iOS | 0.8.0 | Inchangé, ne pas réinstaller |

Sur Android, si l'installation du Controller est refusée (« conflit avec un package »), désinstallez l'ancien Controller puis installez le nouveau : les APK sont signés avec une clé de debug, qui peut changer d'une version à l'autre. Il faut seulement se reconnecter ; les téléphones associés sont enregistrés sur le serveur.

## Spécifique à cette version

| Point | Valeur |
|---|---|
| Node.js | 22.23.4 |
| Schéma de base | 1 (aucune migration) |
| Protocole temps réel | 1 (inchangé : compatible avec les Clients déjà installés) |
| Configuration | Aucun changement dans `nial.env` |

## Limites connues

- Applications non testées sur de vrais appareils : suivre [`TEST-APPAREILS.md`](../../TEST-APPAREILS.md).
- Pas de partage d'écran ni de changement de sortie Bluetooth à distance.
- Un album ou un titre seul est lu en flux ; le téléchargement hors ligne ne concerne que les playlists.
