# Installation — version 0.1.4 (serveur)

**Composants livrés :** serveur central (`nial-control-server-0.1.4.tar.gz`) et ses scripts, Client Android, Controller Android et Client iOS (IPA non signée), avec `SHA256SUMS`. Les applications sont des préversions non testées sur appareils réels, sans partage d'écran (voir [`docs/apps/INSTALLATION-APPS.md`](../../apps/INSTALLATION-APPS.md)).

**Procédure :** suivre [`INSTALLATION.md`](../../../INSTALLATION.md) (qui utilise déjà `VERSION=0.1.4`).

## Spécifique à cette version

| Point | Valeur |
|---|---|
| Node.js | 22.23.4 (installé par le script dans `/opt/nial-control/node`) |
| Version du schéma de base | 1 |
| Version du protocole temps réel | 1 ([spécification](../../protocole/README.md)) |
| Migration depuis une autre version | Aucune : la 0.1.0 n'a jamais été publiée |
| Audit de sécurité | [Rapport du 2026-11-28](../../audit/2026-11-28-audit-v0.1.4.md) : 7 constats corrigés, 0 ouvert |
| Statut | **Préversion** : ne remplit pas encore les critères de publication 1.0.0 (voir le rapport) |

## Vérification après installation

```bash
curl -s http://127.0.0.1:8080/api/health                       # {"status":"ok"}
TOKEN=$(curl -s -X POST http://127.0.0.1:8080/api/auth/login -H 'content-type: application/json' \
  -d '{"identifier":"<admin>","password":"<mot de passe>"}' | node -pe 'JSON.parse(require("fs").readFileSync(0)).accessToken')
curl -s -H "authorization: Bearer $TOKEN" http://127.0.0.1:8080/api/status   # "navidrome": true attendu
stat -c '%a %n' /var/lib/nial-control /var/lib/nial-control/*              # 700 puis 600
```

## Limites connues de cette version

- Aucune interface web ni application mobile : administration par l'API et `dist/cli.js`.
- Réinitialisation de mot de passe par jeton émis par un administrateur (pas d'e-mail).
- Les empreintes SHA-256 des morceaux sont calculées à la première demande de téléchargement (lecture complète une fois) : une très grande playlist peut prendre plusieurs minutes la première fois.
- Testé avec un faux serveur Navidrome ; **à valider sur votre instance réelle**.
- Le téléchargement automatique de Node.js par `install.sh` n'a pas pu être testé dans l'environnement de développement (accès réseau restreint) : la vérification SHA-256 repose sur le même code que celle des archives, qui, elle, est testée.
