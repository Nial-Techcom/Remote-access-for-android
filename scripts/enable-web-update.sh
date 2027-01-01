#!/usr/bin/env bash
# Active (ou desactive) le bouton « Mettre a jour maintenant » de la page web. A lancer en root.
# Usage : enable-web-update.sh [--disable]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
need_root
case "${1:-}" in
  --disable)
    if [ "$SKIP_SYSTEMD" != 1 ]; then
      systemctl disable --now nial-update.path >/dev/null 2>&1 || true
      rm -f /etc/systemd/system/nial-update.path /etc/systemd/system/nial-update.service; systemctl daemon-reload
    fi
    rm -f "$NIAL_ROOT/update-status" "$NIAL_DATA/update-request"
    log "Mise a jour depuis la page web desactivee."; exit 0 ;;
  "") ;;
  *) die "Option inconnue : $1" ;;
esac
# Ces scripts vont etre executes en root sur demande du service : lui ne doit pas pouvoir les modifier.
REL="$(readlink -f "$NIAL_ROOT/current")"; [ -d "$REL" ] || die "NIAL CONTROL n'est pas installe"
[ "$SKIP_SYSTEMD" = 1 ] || chown -R root:root "$REL"
rm -f "$NIAL_DATA/update-request"   # une vieille demande ne doit pas partir maintenant
if [ "$SKIP_SYSTEMD" != 1 ]; then
  install -m 644 "$HERE/../deploy/systemd/nial-update.service" /etc/systemd/system/nial-update.service
  install -m 644 "$HERE/../deploy/systemd/nial-update.path" /etc/systemd/system/nial-update.path
  systemctl daemon-reload; systemctl enable nial-update.path >/dev/null 2>&1; systemctl restart nial-update.path
fi
web_update_status ready
log "Mise a jour depuis la page web activee (onglet Parametres)."
