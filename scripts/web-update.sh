#!/usr/bin/env bash
# Lance par nial-update.service (root) quand un administrateur clique « Mettre a jour maintenant » dans la page web.
# Le contenu de la demande n'est jamais lu : seule la derniere release officielle, plus recente que l'actuelle, peut etre installee.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
umask 022
need_root
rm -f "$NIAL_DATA/update-request"
web_update_status running
if "$HERE/update.sh" --yes --only-newer; then web_update_status ok; else web_update_status failed; exit 1; fi
