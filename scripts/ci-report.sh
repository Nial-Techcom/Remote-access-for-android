#!/usr/bin/env bash
# Publie un extrait de journal de CI sur la branche « ci-report » du dépôt, pour qu'il soit lisible
# sans accès à l'API GitHub. Usage : ci-report.sh <nom> <fichier-journal> <statut>
# Utilise uniquement le GITHUB_TOKEN du workflow (permissions: contents: write). Aucun secret n'est écrit :
# on ne publie que les 400 dernières lignes, et les URL à jeton sont masquées.
set -uo pipefail
name="${1:?nom}"; log="${2:?journal}"; status="${3:-inconnu}"
tmp="$(mktemp -d)"
{
  echo "# $name — $status"
  echo "commit: ${GITHUB_SHA:-?}"
  echo "run: ${GITHUB_RUN_ID:-?} (tentative ${GITHUB_RUN_ATTEMPT:-?})"
  echo "date: $(date -u +%FT%TZ)"
  echo
  if [ -f "$log" ]; then tail -n 400 "$log" | sed -E 's#(https?://)[^/@ ]+@#\1***@#g'; else echo "(pas de journal)"; fi
} > "$tmp/$name.txt"
git config user.name "github-actions"; git config user.email "actions@users.noreply.github.com"
git stash -u -q 2>/dev/null || true
for attempt in 1 2 3; do
  if git ls-remote --exit-code --heads origin ci-report >/dev/null 2>&1; then
    git fetch -q origin ci-report && git checkout -q -B ci-report FETCH_HEAD
  else
    git checkout -q --orphan ci-report && git rm -rq -f . 2>/dev/null || true
  fi
  mkdir -p reports && cp "$tmp/$name.txt" "reports/$name.txt"
  git add reports && git commit -q -m "ci-report: $name ($status)" || true
  if git push -q origin ci-report; then echo "rapport publié : ci-report/reports/$name.txt"; exit 0; fi
  sleep $((attempt * 3))
done
echo "échec de publication du rapport (non bloquant)"; exit 0
