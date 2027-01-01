# Installation de NIAL CONTROL

NIAL CONTROL se compose de **trois morceaux** qui doivent être installés dans cet ordre :

```
 1. Le SERVEUR      → tourne 24 h/24 dans un conteneur Proxmox (LXC)
 2. Le CONTROLLER   → application sur TON téléphone principal (il pilote les autres)
 3. Le CLIENT       → application sur chaque téléphone à piloter
```

Pourquoi cet ordre : le Controller et le Client ne font rien seuls, ils parlent tous les deux au serveur. Sans serveur, il n'y a rien à qui se connecter.

## Parcours complet en 8 étapes

| # | Étape | Où | Détail |
|---|---|---|---|
| 1 | Prévoir l'accès en **HTTPS** (domaine ou Tailscale) | Internet | [§6](#6-exposer-le-serveur-sur-internet) |
| 2 | Créer le conteneur Debian | Proxmox | [§2](#2-créer-le-conteneur-proxmox) |
| 3 | Créer le compte Navidrome dédié | Navidrome | [§3](#3-créer-un-compte-navidrome-dédié) |
| 4 | Installer le serveur | Conteneur | [§4](#4-installer-le-serveur) |
| 5 | Configurer, créer ton compte admin, démarrer | Conteneur | [§5](#5-configurer-et-démarrer) |
| 6 | Installer le **Controller** et te connecter | Ton téléphone | [Applications](#applications-controller-et-client) |
| 7 | Installer le **Client** sur un 2e téléphone et l'associer | 2e téléphone | [Applications](#applications-controller-et-client) |
| 8 | Tester une lecture | Controller | [Applications](#étape-8--tester-une-lecture) |

**À savoir avant de commencer :**

- Les applications **refusent le HTTP** : l'adresse du serveur doit commencer par `https://` avec un certificat reconnu par le téléphone. Un certificat « auto-signé » ne marche pas. Deux solutions simples : un vrai nom de domaine avec Caddy (certificat Let's Encrypt automatique), ou Tailscale (qui fournit des certificats HTTPS pour ses machines). C'est volontaire : tout ce qui passe (jetons, commandes) est ainsi chiffré.
- Tout ce guide a été vérifié en simulation (installation, mise à jour, retour arrière) mais **pas encore sur un vrai Proxmox ni de vrais téléphones**. Si une étape échoue, copiez le message d'erreur : c'est exactement ce qu'il faut pour corriger.
- Le dépôt s'appelle maintenant `Nial-Techcom/Remote-access-for-android` (GitHub redirige l'ancienne adresse).

## 1. Prérequis

| Élément | Minimum | Pourquoi |
|---|---|---|
| Système | Debian 12/13 ou Ubuntu 22.04+ (LXC non privilégié convient) | Le script d'installation cible systemd |
| Ressources | 1 vCPU, 512 Mo de RAM, 4 Go de disque | Le serveur ne transporte pas l'audio (sauf relais) |
| Navidrome | Accessible depuis le serveur en HTTP/HTTPS | Source de la bibliothèque musicale |
| Nom de domaine | Pointant vers votre IP publique (accès hors du réseau local) | Certificat TLS Let's Encrypt |
| Accès sortant | `github.com`, `nodejs.org`, `registry.npmjs.org` | Téléchargement de la release, de Node.js et des dépendances |

Node.js est installé par le script dans `/opt/nial-control/node` (version épinglée, somme SHA-256 vérifiée) : le Node.js du système n'est pas utilisé et reste intact.

## 2. Créer le conteneur (Proxmox)

Interface web : *Créer un CT* → modèle `debian-13-standard` → 1 cœur, 512 Mo de RAM (+ 512 Mo de swap), 4 Go de disque → **« Unprivileged container » coché** → réseau en DHCP ou IP fixe. Aucune option spéciale (nesting, FUSE…) n'est requise.

En ligne de commande sur l'hôte Proxmox :

```bash
pct create 210 local:vztmpl/debian-13-standard_13.0-1_amd64.tar.zst \
  --hostname nial --cores 1 --memory 512 --swap 512 \
  --rootfs local-lvm:4 --unprivileged 1 \
  --net0 name=eth0,bridge=vmbr0,ip=dhcp --onboot 1
pct start 210 && pct enter 210
apt-get update && apt-get install -y curl ca-certificates xz-utils
```

(Adaptez le numéro, le stockage et le nom du modèle : `pveam list local`.)

## 3. Créer un compte Navidrome dédié

Dans l'interface de Navidrome → *Utilisateurs* → créez `nial-service`, **sans** droit administrateur, avec un mot de passe long et unique. Le serveur NIAL n'utilise que ce compte ; les téléphones ne reçoivent **jamais** d'identifiant Navidrome, seulement des liens signés à durée courte.

## 4. Installer le serveur

### Méthode rapide : l'assistant (recommandé)

Dans le conteneur, en root (sans `sudo`) :

```bash
curl -fsSLo nial-setup.sh https://raw.githubusercontent.com/Nial-Techcom/Remote-access-for-android/main/scripts/setup.sh
less nial-setup.sh      # lisez-le : il s'exécute en root (q pour quitter)
bash nial-setup.sh
```

(Dès la release suivant la 0.1.4, il est aussi joint aux fichiers de la release : `.../releases/latest/download/nial-setup.sh`.)

L'assistant te pose les questions (mode d'accès : réseau local, domaine avec reverse proxy distant ou local ; IP du conteneur ; IP de Zoraxy ; Navidrome ; compte administrateur), refuse les valeurs qui feraient planter le serveur (`0.0.0.0` dans un LXC, `XXX`…), télécharge la release en vérifiant sa somme SHA-256, écrit `nial.env` et `navidrome.pass` avec les bons droits, crée l'administrateur, démarre le service et vérifie qu'il répond. Il peut aussi installer **ufw** et fermer tous les ports entrants, sauf le port du serveur (depuis ton réseau local et/ou depuis Zoraxy) et, si tu le veux, SSH. **Le conteneur garde l'accès à Internet** : seul le trafic entrant est filtré. Les règles sont appliquées en dernier, avec 40 secondes pour confirmer : sans réponse « o », elles sont retirées, pour ne pas te bloquer dehors. Dans un conteneur non privilégié, le noyau peut refuser ufw/iptables : l'assistant le détecte et te renvoie vers le pare-feu de Proxmox (CT → Pare-feu). Si NIAL CONTROL est déjà installé, il remplace seulement la configuration (ancienne copie gardée en `nial.env.bak.*`). Option `--version X.Y.Z` pour une version précise.

### Méthode manuelle

Remplacez `0.1.1` par la version voulue (voir [`CHANGELOG.md`](CHANGELOG.md) et [`docs/releases/`](docs/releases/README.md)).

```bash
VERSION=0.1.4
BASE=https://github.com/Nial-Techcom/Remote-access-for-android/releases/download/v$VERSION
cd /root && mkdir -p nial-install && cd nial-install
curl -fsSLO $BASE/nial-control-server-$VERSION.tar.gz
curl -fsSLO $BASE/SHA256SUMS
sha256sum -c --ignore-missing SHA256SUMS            # doit afficher : ...tar.gz: OK
tar -xzf nial-control-server-$VERSION.tar.gz ./scripts
sudo ./scripts/install.sh --tarball nial-control-server-$VERSION.tar.gz --sums SHA256SUMS
```

Le script : crée l'utilisateur système `nial` (sans shell), installe Node.js et le serveur dans `/opt/nial-control/releases/<version>` (lien `current`), installe les unités systemd (service durci + sauvegarde quotidienne), crée `/etc/nial-control/nial.env`, et **ne démarre rien** tant que la configuration n'est pas faite.

Emplacements :

| Chemin | Contenu | Droits |
|---|---|---|
| `/opt/nial-control/` | Node.js, versions installées, lien `current` | root |
| `/etc/nial-control/nial.env` | Configuration | `640 root:nial` |
| `/etc/nial-control/navidrome.pass` | Mot de passe du compte Navidrome | `640 root:nial` |
| `/var/lib/nial-control/` | Base SQLite, clé de signature, secrets de flux | `700 nial` |
| `/var/backups/nial-control/` | Sauvegardes | `700 root` |

## 5. Configurer et démarrer

```bash
sudo nano /etc/nial-control/nial.env        # PUBLIC_URL, NAVIDROME_URL, NAVIDROME_USER
sudo sh -c 'umask 077; cat > /etc/nial-control/navidrome.pass' # collez le mot de passe puis Ctrl+D
sudo chmod 640 /etc/nial-control/navidrome.pass && sudo chown root:nial /etc/nial-control/navidrome.pass

# Premier administrateur (le mot de passe est saisi sans écho, 12 caractères minimum)
sudo -u nial env DATA_DIR=/var/lib/nial-control \
  /opt/nial-control/node/bin/node /opt/nial-control/current/dist/cli.js create-admin <identifiant>

sudo systemctl start nial-control
curl -s http://127.0.0.1:8080/api/health      # {"status":"ok"}
journalctl -u nial-control -n 50 --no-pager
```

Le serveur refuse de démarrer, avec un message clair, si `PUBLIC_URL` n'est pas en HTTPS (en production), si le mot de passe Navidrome est vide, ou si ni `STREAM_BASE_URL` ni `RELAY_ENABLED=1` n'est défini.

**Choix du mode de flux audio** (dans `nial.env`) :

- `RELAY_ENABLED=1` — le serveur relaie l'audio. Le plus simple : un seul point d'entrée. Le serveur consomme de la bande passante pendant la lecture.
- `STREAM_BASE_URL=https://stream.exemple.org` — **flux direct** : une passerelle de flux (`dist/gateway.js`, port 8081) est placée près de Navidrome ; les téléphones lui parlent directement, le serveur central ne voit jamais l'audio. Elle doit partager `STREAM_SECRETS_FILE` avec le serveur. Recommandé dès que plusieurs téléphones jouent en même temps.

## 6. Exposer le serveur sur Internet

Vous avez deux approches ; choisissez en connaissance de cause.

| | Reverse proxy public (Caddy) | VPN (Tailscale / WireGuard) |
|---|---|---|
| Installation sur les téléphones | Aucune | Application VPN, toujours active |
| Surface d'attaque | Port 443 exposé à Internet | Aucun port ouvert |
| Complexité | Faible | Moyenne ; **un seul VPN actif à la fois sur iOS** |
| Pour qui | Usage quotidien simple | Exigence de discrétion maximale |

**Pas de nom de domaine ? Tailscale** — c'est la voie la plus simple pour tester chez soi : installez Tailscale dans le conteneur et sur les téléphones, activez *HTTPS* dans la console Tailscale (DNS → HTTPS Certificates), puis dans le conteneur `tailscale serve --bg --https=443 http://127.0.0.1:8080`. Votre adresse devient `https://<machine>.<réseau>.ts.net`, avec un vrai certificat. Mettez cette adresse dans `PUBLIC_URL` et `TRUST_PROXY=1`. Dans un conteneur LXC non privilégié, Tailscale exige le périphérique TUN : sur l'hôte Proxmox, ajoutez à `/etc/pve/lxc/<id>.conf` les lignes `lxc.cgroup2.devices.allow: c 10:200 rwm` et `lxc.mount.entry: /dev/net/tun dev/net/tun none bind,create=file`, puis redémarrez le conteneur. Les téléphones doivent avoir Tailscale actif pendant l'usage (un seul VPN à la fois sur iOS).

**Zoraxy (ou tout reverse proxy sur une AUTRE machine)** — c'est le cas d'un proxy déjà en place sur votre réseau :

1. *Dans Zoraxy* : ajoutez une règle de proxy HTTP : nom de domaine public → cible `IP-du-conteneur:8080` (protocole HTTP vers le conteneur), avec un certificat Let's Encrypt pour ce domaine, et les WebSocket activés (par défaut). Le téléphone parle en HTTPS à Zoraxy, Zoraxy parle en HTTP au conteneur sur votre réseau local.
2. *Dans le conteneur* (`nano /etc/nial-control/nial.env`) :
   ```
   PUBLIC_URL=https://nial.votre-domaine.fr
   HOST=192.168.1.20            # l'IP LOCALE du conteneur NIAL (pas 0.0.0.0 si vous pouvez l'éviter)
   TRUST_PROXY=1
   TRUSTED_PROXIES=192.168.1.50 # l'IP LOCALE de la machine Zoraxy
   ```
   Pourquoi : par défaut le serveur n'écoute que sur lui-même (`127.0.0.1`), donc Zoraxy ne pourrait pas l'atteindre ; et il ne croit l'adresse du visiteur transmise par un proxy que si ce proxy est déclaré. Sans `TRUSTED_PROXIES`, toutes les requêtes sembleraient venir de Zoraxy : les protections contre les essais de mot de passe se bloqueraient les unes les autres.
3. **Fermez le port 8080 à tout le monde sauf Zoraxy** (pare-feu du conteneur dans Proxmox : *Conteneur → Pare-feu → Ajouter* : Direction `in`, Action `ACCEPT`, Source = IP de Zoraxy, Protocole `tcp`, Port `8080` ; puis activez le pare-feu du conteneur avec la politique d'entrée `DROP`). Pourquoi : ce que Zoraxy transmet est cru sur parole ; si une autre machine du réseau pouvait parler directement au port 8080, elle pourrait falsifier son adresse.
4. `systemctl restart nial-control`, puis depuis un téléphone **hors de votre Wi-Fi** : `https://nial.votre-domaine.fr/api/health` doit afficher `{"status":"ok"}`.
5. Vérifiez l'adresse vue par le serveur : `journalctl -u nial-control -n 5 --no-pager | grep remoteAddress` doit montrer l'IP du visiteur, **pas** celle de Zoraxy. Si c'est celle de Zoraxy, `TRUSTED_PROXIES` est incorrect ou Zoraxy ne transmet pas `X-Forwarded-For`.

Les plages trop larges dans `TRUSTED_PROXIES` (par exemple `0.0.0.0/0`) sont refusées au démarrage, volontairement.

**Reverse proxy** — installez Caddy (`apt install caddy`), reprenez [`deploy/caddy/Caddyfile`](deploy/caddy/Caddyfile) en remplaçant le nom de domaine, puis `systemctl reload caddy`. Ouvrez 80 et 443 uniquement (pare-feu Proxmox ou box). Gardez `HOST=127.0.0.1` : le port 8080 ne doit jamais être joignable depuis l'extérieur.

Contrôles minimaux avant d'ouvrir :

```bash
curl -sI https://nial.exemple.org/api/health | grep -i strict-transport      # HSTS présent
curl -s  https://nial.exemple.org/api/devices                                 # {"error":"Authentification requise"}
nmap -p 8080,8081 <ip-publique>                                               # doivent être filtrés
```

## 7. Sauvegardes

Une sauvegarde quotidienne (03h30) est installée (`nial-backup.timer`) : base, clé de signature, secrets de flux, configuration, avec somme SHA-256 et rétention de 14 exemplaires.

```bash
sudo /opt/nial-control/current/scripts/backup.sh                 # sauvegarde manuelle
sudo systemctl list-timers nial-backup.timer
# Chiffrement (recommandé si vous copiez les sauvegardes hors du serveur) :
echo 'une-phrase-longue' | sudo tee /root/.nial-backup-pass >/dev/null && sudo chmod 600 /root/.nial-backup-pass
# puis ajoutez  Environment=BACKUP_PASSPHRASE_FILE=/root/.nial-backup-pass  dans nial-backup.service
sudo /opt/nial-control/current/scripts/restore.sh /var/backups/nial-control/nial-backup-<date>.tar.gz
```

**Copiez les sauvegardes hors du conteneur** (autre machine, stockage Proxmox Backup Server…). **Sauvegardez aussi le conteneur lui-même** via la sauvegarde Proxmox habituelle. La clé `server-signing.key` est vitale : si elle est perdue, tous les téléphones doivent être ré-associés.

## Vérifier que le serveur fonctionne (page web)

Ouvrez `https://ton-domaine/` dans un navigateur : la pastille en haut doit afficher **« API : en ligne ✓ »**. Connectez-vous avec votre compte administrateur pour voir la version, l'état de Navidrome, créer un code d'association et gérer les appareils. Cette page est volontairement simple : le pilotage de la musique se fait dans l'application Controller.

## Applications (Controller et Client)

Les APK/IPA sont dans la release GitHub, à côté de `SHA256SUMS`. Comptez 5 minutes par téléphone.

### Télécharger et vérifier

Sur un ordinateur (ou dans Termux) :

```bash
VERSION=0.1.4
BASE=https://github.com/Nial-Techcom/Remote-access-for-android/releases/download/v$VERSION
curl -fsSLO $BASE/SHA256SUMS
curl -fsSLO $BASE/NIAL-Controller-Android-v$VERSION.apk
curl -fsSLO $BASE/NIAL-Client-Android-v$VERSION.apk
# (iPhone : NIAL-Controller-iOS-v$VERSION.ipa ou NIAL-Client-iOS-v$VERSION.ipa, à signer ensuite)
sha256sum -c --ignore-missing SHA256SUMS     # chaque ligne doit finir par : OK
```

Pourquoi vérifier : l'application aura accès à ton serveur. La somme prouve que le fichier est celui produit par GitHub, sans modification en route.

### Étape 6 — Controller (ton téléphone principal)

**Android :** transfère l'APK sur le téléphone, ouvre-le, autorise « Installer des applis inconnues » pour l'application qui l'ouvre, installe, puis **retire l'autorisation**. Ouvre *NIAL Controller*, saisis `https://ton-domaine`, ton identifiant admin (créé à l'étape 5) et ton mot de passe. L'icône nuage en haut à droite passe au vert : tu es connecté en temps réel.

**Utiliser l'adresse locale en http (sans HTTPS) :** dans `/etc/nial-control/nial.env` mets `PUBLIC_URL=http://192.168.1.129:8080` et `ALLOW_LAN_HTTP=1`, puis `systemctl restart nial-control`. Dans les apps, saisis la même adresse `http://…`. Seules les adresses locales (192.168.x.x, 10.x, 172.16-31.x, `.local`) sont acceptées en http ; tout le reste exige https. Attention : sur ce lien, mots de passe et jetons ne sont pas chiffrés.

### Exemple de configuration : Clients en local, Controllers par le domaine

Cas : Navidrome sur `192.168.1.104:4533`, serveur NIAL dans le CT `192.168.1.129`, reverse proxy Zoraxy sur `192.168.1.100`, domaine `nial-control.nial-tech.com` (Cloudflare). Les Clients utilisent `http://192.168.1.129:8080`, les Controllers le domaine en https.

```
NODE_ENV=production
HOST=192.168.1.129          # l'IP du CT (pas 0.0.0.0 dans un LXC sans IPv6, pas une URL)
PORT=8080
PUBLIC_URL=https://nial-control.nial-tech.com
ALLOW_LAN_HTTP=1
RELAY_ENABLED=1
STREAM_BASE_URL=http://192.168.1.129:8080   # les Clients lisent la musique en local
TRUST_PROXY=1
TRUSTED_PROXIES=192.168.1.100               # IP locale réelle de Zoraxy (jamais XXX ni 0.0.0.0/0)
DATA_DIR=/var/lib/nial-control
LOG_LEVEL=info
NAVIDROME_URL=http://192.168.1.104:4533
NAVIDROME_USER=nial-service
NAVIDROME_PASSWORD_FILE=/etc/nial-control/navidrome.pass
```

Après modification : `systemctl restart nial-control`, `sleep 4`, puis `curl http://192.168.1.129:8080/api/health`. Si le service tourne en boucle (`activating`), lis la cause avec `journalctl -u nial-control -n 20 --no-pager`. Donne une **IP fixe** au CT dans Proxmox, sinon `HOST` ne correspondra plus après un changement d'adresse.

Pour le domaine : DNS Cloudflare vers ton IP publique, port 443 de la box redirigé vers Zoraxy, règle Zoraxy vers `http://192.168.1.129:8080`. Une erreur 521 de Cloudflare signifie que l'origine (box ou Zoraxy) n'est pas joignable.

**PC Windows :** lance `NIAL-Controller-Windows-v….exe` (Windows peut afficher un avertissement SmartScreen car l'installateur n'est pas signé : clique « Informations complémentaires » puis « Exécuter quand même »).

**PC Debian/Ubuntu :** `apt install ./NIAL-Controller-Linux-v….deb` (dans le CT sans sudo : `apt install ...` en root), puis `nial-controller`.

**iPhone :** installe `NIAL-Controller-iOS-v….ipa` (non signée : à signer avec ton outil habituel, AltStore, Sideloadly, LiveContainer…), puis même connexion que sur Android. N'importe quel téléphone, Android ou iPhone, peut donc être le Controller, et n'importe quel téléphone, Android ou iPhone, peut être piloté (Client).

### Étape 7 — Client (chaque téléphone à piloter)

1. **Dans le Controller** : bouton **+** → donne un nom au téléphone (ex. « Salon ») → un **code** s'affiche, valable 10 minutes et utilisable une seule fois. Pourquoi : c'est la preuve que c'est bien toi qui ajoutes ce téléphone.
2. **Sur le 2e téléphone** :
   - *Android* : installe `NIAL-Client-Android-v….apk`, ouvre-le, accepte les notifications et Bluetooth.
   - *iPhone* : l'IPA n'est pas signée, signe-la d'abord avec ton outil habituel (AltStore, Sideloadly, LiveContainer…), puis ouvre l'app.
3. Saisis `https://ton-domaine` et le code, puis **Associer cet appareil**. Le téléphone crée sa propre clé secrète (qui ne quitte jamais le téléphone) et la déclare au serveur.
4. **Dans le Controller** : le téléphone apparaît « En attente de validation » → **Valider**. Pourquoi : même avec le bon code, rien n'est autorisé sans ton accord explicite.
5. Sur Android, désactive l'optimisation de batterie pour *NIAL Client* (Paramètres → Applications → Batterie → Sans restriction), sinon le système peut couper la connexion.

### Étape 8 — Tester une lecture

Dans le Controller → onglet **Bibliothèque** → ouvre une playlist → **Lire sur un téléphone** → choisis le mode **Flux** puis le téléphone → le morceau doit démarrer sur le téléphone. Reviens dans **Téléphones** → touche le téléphone : pause, volume, suivant, et la sortie audio (Bluetooth si connecté) s'affichent.
Teste ensuite **Téléchargement** (mode hors ligne) : coupe le Wi-Fi du téléphone, la musique doit continuer à jouer depuis le stockage.

### Si ça ne marche pas

| Symptôme | Cause probable | Action |
|---|---|---|
| « L'adresse doit commencer par https:// » | HTTP saisi | Utiliser l'adresse HTTPS (voir §6) |
| Le Controller n'arrive pas à se connecter | Domaine, certificat ou pare-feu | Ouvrir `https://ton-domaine/api/health` dans le navigateur du téléphone : doit afficher `{"status":"ok"}` |
| « Code invalide ou expiré » | Plus de 10 min, ou déjà utilisé | Créer un nouveau code avec **+** |
| Le téléphone reste « Hors ligne » | Optimisation de batterie, heure du téléphone fausse | Désactiver l'optimisation ; activer l'heure automatique |
| La lecture ne démarre pas en mode Flux | Navidrome injoignable depuis le serveur | `/api/status` doit indiquer `"navidrome": true` |

Pour tester pas à pas sur de vrais appareils : [`docs/TEST-APPAREILS.md`](docs/TEST-APPAREILS.md).

Limites de cette préversion (pas de partage d'écran, pas de changement de sortie Bluetooth à distance…) : voir [`docs/apps/INSTALLATION-APPS.md`](docs/apps/INSTALLATION-APPS.md).

## Mises à jour et retour arrière

Voir [`UPDATE.md`](UPDATE.md).

## 9. Dépannage

| Symptôme | Cause probable | Action |
|---|---|---|
| `Configuration invalide : …` au démarrage | Variable manquante ou incorrecte | `journalctl -u nial-control -n 20`, corriger `nial.env` |
| `/api/status` indique `"navidrome": false` | URL, compte ou mot de passe Navidrome incorrect | Tester `curl $NAVIDROME_URL/rest/ping.view?u=…` |
| Les téléphones ne se connectent pas | Le proxy ne laisse pas passer les WebSocket, ou `PUBLIC_URL` incorrect | Vérifier `wss://…/ws/device` ; Caddy gère les WebSocket par défaut |
| Toutes les IP apparaissent comme `127.0.0.1` | `TRUST_PROXY=0` derrière un proxy | Mettre `TRUST_PROXY=1` (uniquement derrière un proxy **sur la même machine**) |
| Les limites de débit bloquent tout le monde à la fois | Le proxy est sur une **autre** machine : seul le proxy local (127.0.0.1) est de confiance, toutes les requêtes semblent venir du proxy | Installer Caddy dans le même conteneur que NIAL CONTROL |
| La lecture démarre puis s'arrête (`429`) | Plus de 4 transferts simultanés pour un appareil | Normal : limite de protection |
| `La base de données est en version N, plus récente…` | Retour arrière sans restaurer la base | Voir `UPDATE.md`, section « Retour arrière » |

## 10. Désinstallation

```bash
sudo systemctl disable --now nial-control nial-backup.timer
sudo rm -rf /opt/nial-control /etc/systemd/system/nial-*.{service,timer}
# Données et sauvegardes : supprimez-les seulement si vous êtes certain
# sudo rm -rf /var/lib/nial-control /etc/nial-control /var/backups/nial-control
sudo userdel nial
```
