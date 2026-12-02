#!/usr/bin/env bash
# Assistant d'installation de NIAL CONTROL : pose des questions, écrit /etc/nial-control/nial.env à votre place,
# installe le serveur (SHA-256 vérifiée), crée l'administrateur, démarre et vérifie.
#
# Usage (en root dans le conteneur, sans sudo) :
#   curl -fsSLo nial-setup.sh https://github.com/Nial-Techcom/Remote-access-for-android/releases/latest/download/nial-setup.sh
#   less nial-setup.sh        # lisez-le avant de l'exécuter : il tourne en root
#   bash nial-setup.sh
#
# Options :  --version X.Y.Z    version précise (sinon la dernière release)
#            -v, --verbose      mode verbeux : détaille chaque étape, affiche les commandes et leur sortie
#                               (sans l'option, l'assistant le demande au démarrage)
#            --env-only FICHIER écrit seulement la configuration dans FICHIER (aucune installation ; pour tester)
set -euo pipefail

REPO="Nial-Techcom/Remote-access-for-android"
NIAL_ETC="${NIAL_ETC:-/etc/nial-control}"; NIAL_ROOT="${NIAL_ROOT:-/opt/nial-control}"; NIAL_DATA="${NIAL_DATA:-/var/lib/nial-control}"
VERSION=""; ENV_ONLY=""; VERBOSE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:-}"; shift ;;
    -v|--verbose) VERBOSE=1 ;;
    --env-only) ENV_ONLY="${2:-}"; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Option inconnue : $1" >&2; exit 2 ;;
  esac; shift
done

say()  { printf '\n\033[1m%s\033[0m\n' "$*"; }
vinfo() { [ "$VERBOSE" = 1 ] && printf '  \033[2m%s\033[0m\n' "$*" >&2 || true; }
run()  { vinfo "+ $*"; "$@"; }   # exécute une commande en l'affichant en mode verbeux
info() { printf '  %s\n' "$*"; }
warn() { printf '\033[33mAttention : %s\033[0m\n' "$*" >&2; }
die()  { printf '\033[31mErreur : %s\033[0m\n' "$*" >&2; exit 1; }

# --- entrée : le terminal, même si le script est lancé par « curl | bash » ---
if [ -t 0 ] || [ "${NIAL_STDIN:-0}" = 1 ]; then IN=/dev/stdin; elif [ -r /dev/tty ] && : </dev/tty 2>/dev/null; then IN=/dev/tty; else IN=/dev/stdin; fi

# ask VAR "Question" "défaut" [validateur]  : redemande tant que la réponse est refusée
ask() {
  local var="$1" q="$2" def="${3:-}" chk="${4:-}" a
  while :; do
    printf '%s%s : ' "$q" "${def:+ [$def]}" >&2
    IFS= read -r a <"$IN" || die "Entrée fermée"
    a="${a:-$def}"
    if [ -z "$chk" ] || "$chk" "$a"; then printf -v "$var" '%s' "$a"; return; fi
  done
}
ask_secret() {   # ask_secret VAR "Question" : saisie sans écho
  local var="$1" q="$2" a
  printf '%s : ' "$q" >&2
  IFS= read -rs a <"$IN" || die "Entrée fermée"; printf '\n' >&2
  printf -v "$var" '%s' "$a"
}
yesno() {  # yesno "Question" o|n  → code 0 si oui
  local a def="${2:-o}"
  printf '%s [%s] : ' "$1" "$([ "$def" = o ] && echo O/n || echo o/N)" >&2
  IFS= read -r a <"$IN" || die "Entrée fermée"; a="${a:-$def}"
  case "${a,,}" in o|oui|y|yes) return 0 ;; *) return 1 ;; esac
}

# --- validateurs (mêmes règles que le serveur, pour éviter un service qui plante au démarrage) ---
# shellcheck disable=SC2206
is_ipv4() { local IFS=.; local -a o=($1); [ "${#o[@]}" -eq 4 ] || return 1; local x; for x in "${o[@]}"; do [[ "$x" =~ ^[0-9]{1,3}$ ]] && [ "$x" -le 255 ] || return 1; done; }
# shellcheck disable=SC2206
is_private_ipv4() {
  is_ipv4 "$1" || return 1; local IFS=.; local -a o=($1)
  [ "${o[0]}" = 10 ] || [ "${o[0]}" = 127 ] || { [ "${o[0]}" = 172 ] && [ "${o[1]}" -ge 16 ] && [ "${o[1]}" -le 31 ]; } || { [ "${o[0]}" = 192 ] && [ "${o[1]}" = 168 ]; }
}
v_host() {
  [ "$1" != 0.0.0.0 ] || { warn "0.0.0.0 fait planter le serveur dans un conteneur LXC sans IPv6 : donnez l'adresse IP du conteneur."; return 1; }
  is_ipv4 "$1" || { warn "Adresse IPv4 attendue (ex. 192.168.1.129)."; return 1; }
}
v_private_ip() { is_private_ipv4 "$1" || { warn "Adresse locale attendue (192.168.x.x, 10.x.x.x ou 172.16-31.x.x)."; return 1; }; }
v_domain() { [[ "$1" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$ ]] || { warn "Nom de domaine attendu, sans https:// (ex. nial.exemple.fr)."; return 1; }; }
v_port() { [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ] || { warn "Port invalide."; return 1; }; }
v_http_url() { [[ "$1" =~ ^https?://[A-Za-z0-9._-]+(:[0-9]+)?(/.*)?$ ]] || { warn "Adresse du type http://192.168.1.104:4533 attendue."; return 1; }; }
v_user() { [[ "$1" =~ ^[A-Za-z0-9._@-]{2,64}$ ]] || { warn "2 à 64 caractères : lettres, chiffres, . _ - @"; return 1; }; }
v_cidr() {
  local ip mask
  if [[ "$1" =~ ^([0-9.]+)/([0-9]{1,2})$ ]]; then ip="${BASH_REMATCH[1]}"; mask="${BASH_REMATCH[2]}"; fi   # copié avant is_ipv4, qui réécrit BASH_REMATCH
  { [ -n "${ip:-}" ] && is_ipv4 "$ip" && [ "$mask" -ge 8 ] && [ "$mask" -le 32 ]; } \
    || { warn "Réseau du type 192.168.1.0/24 attendu (masque de 8 à 32 : un réseau plus large que /8 est refusé)."; return 1; }
}
v_ssh_port() { [ -z "$1" ] || v_port "$1"; }
v_nonempty() { [ -n "$1" ] || { warn "Valeur obligatoire."; return 1; }; }

default_ip() { ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1; }

say "NIAL CONTROL — assistant d'installation"
info "Je vais vous poser quelques questions, puis écrire la configuration à votre place."
info "Rien n'est envoyé nulle part : tout reste dans ce conteneur. Ctrl+C pour quitter à tout moment."

if [ -z "$VERBOSE" ]; then
  if yesno "Mode verbeux (détaille chaque étape et affiche les commandes) ?" n; then VERBOSE=1; else VERBOSE=0; fi
fi
[ "$VERBOSE" = 1 ] && info "Mode verbeux activé."

if [ -z "$ENV_ONLY" ]; then
  [ "$(id -u)" = 0 ] || die "Lancez ce script en root (dans un conteneur Proxmox : directement, sans sudo)."
  for c in curl tar sha256sum; do command -v "$c" >/dev/null || die "Commande manquante : $c (apt-get install -y $c)"; done
  command -v ip >/dev/null || warn "Commande « ip » absente : je ne pourrai pas deviner l'adresse du conteneur."
fi

# ---------------------------------------------------------------- 1. mode d'accès
say "1/5  Comment accéderez-vous au serveur ?"
cat >&2 <<'T'
  1) Réseau local seulement (http://IP:8080). Le plus simple pour tester.
     Mots de passe et jetons ne sont pas chiffrés sur votre réseau : à réserver à un réseau de confiance.
  2) Un nom de domaine en HTTPS, avec un reverse proxy sur une AUTRE machine (Zoraxy, Nginx Proxy Manager…).
  3) Un nom de domaine en HTTPS, avec un reverse proxy sur CETTE machine (Caddy…).
T
ask MODE "Votre choix" "1" ""
case "$MODE" in 1|2|3) ;; *) die "Choix invalide : $MODE" ;; esac

# ---------------------------------------------------------------- 2. réseau
say "2/5  Adresses"
DEF_IP="$(default_ip || true)"
if [ "$MODE" = 3 ]; then HOST_IP=127.0.0.1; info "Le serveur écoutera seulement sur 127.0.0.1 (le proxy local s'y connecte)."
else ask HOST_IP "Adresse IP de CE conteneur (celle que les téléphones joignent)" "$DEF_IP" v_host; fi
ask PORT "Port du serveur" "8080" v_port

DOMAIN=""; PROXY_IP=""; LAN_CLIENTS=0
case "$MODE" in
  1) PUBLIC_URL="http://$HOST_IP:$PORT"; ALLOW_LAN=1; TRUST=0; STREAM_BASE="" ;;
  2|3)
    ask DOMAIN "Nom de domaine public (sans https://)" "" v_domain
    PUBLIC_URL="https://$DOMAIN"; ALLOW_LAN=0; TRUST=1; STREAM_BASE=""
    if [ "$MODE" = 2 ]; then
      ask PROXY_IP "Adresse IP locale de la machine du reverse proxy (ex. Zoraxy)" "" v_private_ip
    fi
    if [ "$MODE" = 2 ] && yesno "Vos téléphones Client se connectent-ils aussi en local, en http://$HOST_IP:$PORT ?" o; then
      LAN_CLIENTS=1; ALLOW_LAN=1; STREAM_BASE="http://$HOST_IP:$PORT"
      info "Les Clients liront la musique directement par l'adresse locale (sans passer par Internet)."
    fi ;;
esac

# ---------------------------------------------------------------- 3. Navidrome
say "3/5  Navidrome"
info "Créez dans Navidrome un compte DÉDIÉ, sans droit administrateur (ex. nial-service)."
ask NAVI_URL "Adresse de Navidrome" "http://192.168.1.104:4533" v_http_url
ask NAVI_USER "Nom du compte Navidrome dédié" "nial-service" v_user
while :; do ask_secret NAVI_PASS "Mot de passe de ce compte (la saisie n'apparaît pas)"; [ -n "$NAVI_PASS" ] && break; warn "Mot de passe obligatoire."; done

# ---------------------------------------------------------------- pare-feu
say "Pare-feu"
info "Je peux installer nftables et fermer tous les ports entrants sauf ceux qui sont nécessaires :"
info "le serveur (port $PORT, seulement depuis les adresses autorisées) et, si vous le voulez, SSH."
info "Les connexions sortantes (Navidrome, mises à jour) restent libres."
FW=0; FW_NET=""; SSH_PORT=""
if yesno "Installer et activer ce pare-feu dans le conteneur ?" o; then
  FW=1
  NET_DEF="${HOST_IP%.*}.0/24"; [ "$MODE" = 3 ] && NET_DEF="$(default_ip | sed 's/\.[0-9]*$/.0\/24/')"
  ask FW_NET "Réseau local autorisé à joindre le serveur et SSH" "${NET_DEF:-192.168.1.0/24}" v_cidr
  SSH_DEF=""; ss -ltn 2>/dev/null | grep -q ':22 ' && SSH_DEF=22
  ask SSH_PORT "Port SSH à garder ouvert depuis ce réseau (vide = aucun : la console Proxmox suffit)" "$SSH_DEF" v_ssh_port
  info "Sans pare-feu dans le conteneur, pensez à celui de Proxmox (CT → Pare-feu) : mêmes règles, appliquées de l'extérieur."
fi

# ---------------------------------------------------------------- 4. administrateur
say "4/5  Compte administrateur NIAL"
if [ -z "$ENV_ONLY" ]; then
  ask ADMIN_USER "Identifiant de l'administrateur" "admin" v_user
  info "Le mot de passe (12 caractères minimum) vous sera demandé à l'étape d'installation."
fi

# ---------------------------------------------------------------- récapitulatif
say "5/5  Récapitulatif"
cat >&2 <<R
  Adresse publique vue par les apps : $PUBLIC_URL
  Le serveur écoute sur             : $HOST_IP:$PORT
  Reverse proxy de confiance        : $([ "$TRUST" = 1 ] && echo "oui${PROXY_IP:+ ($PROXY_IP)}" || echo non)
  Clients en http local             : $([ "$ALLOW_LAN" = 1 ] && echo oui || echo non)
  Navidrome                         : $NAVI_URL (compte $NAVI_USER)
  Pare-feu                          : $([ "$FW" = 1 ] && echo "oui (réseau $FW_NET${SSH_PORT:+, SSH $SSH_PORT})" || echo non)
R
yesno "Écrire la configuration et installer ?" o || die "Annulé. Rien n'a été modifié."

# ---------------------------------------------------------------- écriture du .env
write_env() {  # write_env FICHIER
  {
    echo "# NIAL CONTROL - configuration générée par setup.sh le $(date -u +%FT%TZ). Modifiable à la main."
    echo "NODE_ENV=production"
    echo "HOST=$HOST_IP"
    echo "PORT=$PORT"
    echo "PUBLIC_URL=$PUBLIC_URL"
    [ "$ALLOW_LAN" = 1 ] && echo "ALLOW_LAN_HTTP=1"
    echo "DATA_DIR=$NIAL_DATA"
    echo "LOG_LEVEL=info"
    echo "TRUST_PROXY=$TRUST"
    [ -n "$PROXY_IP" ] && echo "TRUSTED_PROXIES=$PROXY_IP"
    echo "NAVIDROME_URL=$NAVI_URL"
    echo "NAVIDROME_USER=$NAVI_USER"
    echo "NAVIDROME_PASSWORD_FILE=$NIAL_ETC/navidrome.pass"
    echo "RELAY_ENABLED=1"
    [ -n "$STREAM_BASE" ] && echo "STREAM_BASE_URL=$STREAM_BASE"
    echo "ALLOWED_ORIGINS="
  } >"$1"
}

# Règles nftables : tout entrant est refusé, sauf boucle locale, connexions déjà établies, ping, DHCP,
# SSH et le port du serveur depuis les sources autorisées. Le sortant reste libre.
write_ruleset() {  # write_ruleset FICHIER
  local srcs=""
  case "$MODE" in
    1) srcs="$FW_NET" ;;
    2) srcs="$PROXY_IP"; [ "$LAN_CLIENTS" = 1 ] && srcs="$srcs, $FW_NET" ;;
    3) srcs="" ;;   # le proxy est sur cette machine : seul 127.0.0.1 (boucle locale) joint le serveur
  esac
  {
    echo "#!/usr/sbin/nft -f"
    echo "# Généré par NIAL setup.sh le $(date -u +%FT%TZ). Recharger : nft -f /etc/nftables.conf"
    echo "flush ruleset"
    echo "table inet nial_fw {"
    echo "  chain input {"
    echo "    type filter hook input priority 0; policy drop;"
    echo "    iif lo accept"
    echo "    ct state established,related accept"
    echo "    ct state invalid drop"
    echo "    meta l4proto { icmp, ipv6-icmp } accept"
    echo "    udp sport 67 udp dport 68 accept"
    [ -n "$SSH_PORT" ] && echo "    ip saddr $FW_NET tcp dport $SSH_PORT accept"
    [ -n "$srcs" ] && echo "    ip saddr { $srcs } tcp dport $PORT accept"
    echo "  }"
    echo "  chain forward { type filter hook forward priority 0; policy drop; }"
    echo "  chain output  { type filter hook output priority 0; policy accept; }"
    echo "}"
  } >"$1"
}

if [ -n "$ENV_ONLY" ]; then
  ( umask 027; write_env "$ENV_ONLY" )
  [ "$FW" = 1 ] && write_ruleset "$ENV_ONLY.nft"
  say "Configuration écrite dans $ENV_ONLY (mot de passe Navidrome non écrit : mode --env-only)."
  exit 0
fi

# ---------------------------------------------------------------- installation
if [ -L "$NIAL_ROOT/current" ]; then
  say "NIAL CONTROL est déjà installé : je ne réinstalle pas, je remplace seulement la configuration."
  if [ -f "$NIAL_ETC/nial.env" ]; then cp -p "$NIAL_ETC/nial.env" "$NIAL_ETC/nial.env.bak.$(date +%s)"; info "Ancienne configuration sauvegardée (nial.env.bak.*)."; fi
else
  say "Téléchargement et installation du serveur"
  if [ -z "$VERSION" ]; then
    VERSION="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"v\{0,1\}\([^"]*\)".*/\1/p' | head -n1 || true)"
    [ -n "$VERSION" ] || { warn "Impossible de lire la dernière version."; ask VERSION "Version à installer (ex. 0.1.4)" "" v_nonempty; }
  fi
  [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || die "Version invalide : $VERSION"
  info "Version : $VERSION"
  W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
  BASE="https://github.com/$REPO/releases/download/v$VERSION"
  CURLQ=(-fsSL); [ "$VERBOSE" = 1 ] && CURLQ=(-fSL --progress-bar)
  vinfo "Dossier de travail : $W"
  run curl "${CURLQ[@]}" -o "$W/nial-control-server-$VERSION.tar.gz" "$BASE/nial-control-server-$VERSION.tar.gz" || die "Téléchargement impossible ($BASE). La release v$VERSION existe-t-elle ?"
  run curl "${CURLQ[@]}" -o "$W/SHA256SUMS" "$BASE/SHA256SUMS" || die "SHA256SUMS introuvable."
  vinfo "Vérification de la somme SHA-256 (protège contre un fichier corrompu ou modifié)"
  ( cd "$W" && sha256sum -c --ignore-missing SHA256SUMS ) || die "Somme SHA-256 incorrecte : archive refusée."
  ( cd "$W" && run tar -xzf "nial-control-server-$VERSION.tar.gz" ./scripts )
  # install.sh crée l'utilisateur système, Node.js, le service systemd et la configuration d'exemple
  vinfo "+ install.sh (utilisateur système, Node.js, serveur, service systemd)"
  if [ "$VERBOSE" = 1 ]; then
    ( cd "$W" && bash ./scripts/install.sh --tarball "nial-control-server-$VERSION.tar.gz" --sums SHA256SUMS ) </dev/null 2>&1 | sed 's/^/  | /'
    [ "${PIPESTATUS[0]}" = 0 ] || die "install.sh a échoué (voir ci-dessus)."
  else
    ( cd "$W" && bash ./scripts/install.sh --tarball "nial-control-server-$VERSION.tar.gz" --sums SHA256SUMS ) </dev/null >"$W/install.log" 2>&1 \
      || { tail -n 25 "$W/install.log" | sed 's/^/  | /' >&2; die "install.sh a échoué (relancez avec --verbose pour tout voir)."; }
    info "Serveur installé."
  fi
fi

# --- configuration et mot de passe Navidrome (droits 640 root:nial) ---
( umask 027; write_env "$NIAL_ETC/nial.env" )
( umask 077; printf '%s' "$NAVI_PASS" >"$NIAL_ETC/navidrome.pass" )
chmod 640 "$NIAL_ETC/nial.env" "$NIAL_ETC/navidrome.pass"; chown root:nial "$NIAL_ETC/nial.env" "$NIAL_ETC/navidrome.pass"
unset NAVI_PASS
info "Configuration écrite : $NIAL_ETC/nial.env"
if [ "$VERBOSE" = 1 ]; then
  vinfo "Contenu de nial.env (le mot de passe Navidrome est dans un fichier séparé, jamais affiché) :"
  sed 's/^/    /' "$NIAL_ETC/nial.env" >&2
  # shellcheck disable=SC2012
  ls -l "$NIAL_ETC/nial.env" "$NIAL_ETC/navidrome.pass" | sed 's/^/    /' >&2
fi

# --- joignabilité de Navidrome (avertissement seulement) ---
if curl -fsS -m 5 "$NAVI_URL/ping" >/dev/null 2>&1; then info "Navidrome répond."; else warn "Navidrome ne répond pas sur $NAVI_URL (le serveur démarrera quand même)."; fi

# --- administrateur : le mot de passe est saisi par le programme, sans écho ---
say "Création de l'administrateur « $ADMIN_USER »"
if runuser -u nial -- env DATA_DIR="$NIAL_DATA" "$NIAL_ROOT/node/bin/node" "$NIAL_ROOT/current/dist/cli.js" create-admin "$ADMIN_USER" <"$IN"; then :
else warn "Création non terminée (compte déjà existant ?). Vous pourrez la refaire : runuser -u nial -- env DATA_DIR=$NIAL_DATA $NIAL_ROOT/node/bin/node $NIAL_ROOT/current/dist/cli.js create-admin <identifiant>"; fi

# --- pare-feu : appliqué EN DERNIER, avec retour automatique si vous perdez la main ---
apply_firewall() {
  say "Pare-feu"
  if ! command -v nft >/dev/null; then
    run apt-get install -y nftables >/dev/null 2>&1 || { warn "Installation de nftables impossible : pare-feu ignoré."; return 0; }
  fi
  local rules; rules="$(mktemp)"; write_ruleset "$rules"
  vinfo "Règles :"; [ "$VERBOSE" = 1 ] && sed 's/^/    /' "$rules" >&2
  nft -c -f "$rules" 2>/dev/null || { warn "Règles refusées par nft (conteneur non privilégié ?) : pare-feu ignoré. Utilisez le pare-feu de Proxmox (CT → Pare-feu)."; rm -f "$rules"; return 0; }
  [ -f /etc/nftables.conf ] && cp -p /etc/nftables.conf "/etc/nftables.conf.bak.$(date +%s)"
  if ! nft -f "$rules" 2>/dev/null; then warn "Le noyau du conteneur refuse ces règles : pare-feu ignoré. Utilisez celui de Proxmox (CT → Pare-feu)."; rm -f "$rules"; return 0; fi
  warn "Pare-feu appliqué. Vérifiez MAINTENANT depuis un autre appareil : http://$HOST_IP:$PORT/api/health${SSH_PORT:+ et SSH}."
  local a=""
  printf 'Tout fonctionne ? Répondez « o » dans 40 secondes pour le garder (sinon il sera retiré) : ' >&2
  IFS= read -r -t 40 a <"$IN" || true
  case "${a,,}" in
    o|oui|y|yes)
      install -m 644 "$rules" /etc/nftables.conf
      systemctl enable nftables >/dev/null 2>&1 || warn "Impossible d'activer nftables au démarrage : les règles disparaîtront au redémarrage."
      info "Pare-feu conservé et activé au démarrage (/etc/nftables.conf)." ;;
    *) nft delete table inet nial_fw 2>/dev/null || true; warn "Pare-feu retiré (pas de confirmation). Relancez l'assistant pour réessayer." ;;
  esac
  rm -f "$rules"
}

# --- démarrage et contrôle ---
say "Démarrage"
run systemctl restart nial-control
OK=0; for _ in 1 2 3 4 5 6 7 8 9 10; do sleep 1; if curl -fsS -m 3 "http://$HOST_IP:$PORT/api/health" 2>/dev/null | grep -q '"ok"'; then OK=1; break; fi; done
if [ "$OK" = 1 ]; then
  say "Le serveur fonctionne."
  if [ "$VERBOSE" = 1 ]; then
    vinfo "Réponse de /api/health : $(curl -fsS -m 3 "http://$HOST_IP:$PORT/api/health")"
    vinfo "État du service : $(systemctl is-active nial-control), démarrage automatique : $(systemctl is-enabled nial-control)"
    journalctl -u nial-control -n 8 --no-pager 2>/dev/null | sed 's/^/    /' >&2 || true
  fi
  info "Page web d'administration : http://$HOST_IP:$PORT/"
  info "Dans les apps Client/Controller, saisissez : $([ "$MODE" = 1 ] && echo "http://$HOST_IP:$PORT" || echo "$PUBLIC_URL$([ "$LAN_CLIENTS" = 1 ] && echo " (ou http://$HOST_IP:$PORT en local)")")"
  [ "$MODE" = 1 ] || info "Pensez à régler le reverse proxy : $DOMAIN → http://$HOST_IP:$PORT (et pare-feu : port $PORT ouvert seulement au proxy)."
  info "Donnez une IP fixe à ce conteneur (Proxmox → Réseau), sinon « HOST » ne correspondra plus si l'adresse change."
  [ "$FW" != 1 ] || apply_firewall
else
  warn "Le serveur ne répond pas. Cause probable :"
  journalctl -u nial-control -n 12 --no-pager 2>/dev/null | sed 's/^/  | /' || true
  die "Corrigez $NIAL_ETC/nial.env puis : systemctl restart nial-control"
fi
