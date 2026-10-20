#!/usr/bin/env bash
# Health check for this machine's runners: service state and disk per runner.
# With GH_ADMIN_TOKEN set, also shows what GitHub sees (online/offline, busy).
#
#   sudo ./status.sh
set -euo pipefail
# shellcheck source=runner/lib.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"

printf '%-40s %-10s %8s\n' RUNNER SERVICE WORK-DIR
shopt -s nullglob
orgs=()
for dir in "$GHRK_BASE"/*/runner-*; do
  org=$(basename "$(dirname "$dir")"); n=${dir##*/runner-}
  unit=$(service_of "$dir" || true)
  if [ -n "$unit" ]; then state=$(systemctl is-active "$unit" 2>/dev/null || true); else state=no-service; fi
  printf '%-40s %-10s %8s\n' "$(runner_name "$org" "$n")" "$state" \
    "$(du -sh "$dir/_work" 2>/dev/null | cut -f1 || echo -)"
  [[ " ${orgs[*]} " == *" $org "* ]] || orgs+=("$org")
done

echo
df -h "$GHRK_BASE" | awk 'NR==2 {print "disk free under '"$GHRK_BASE"': " $4 " of " $2}'

if [ -n "${GH_ADMIN_TOKEN:-}" ]; then
  for org in "${orgs[@]}"; do
    echo; echo "github.com/$org sees:"
    curl -fsSL -H "Authorization: Bearer $GH_ADMIN_TOKEN" -H "Accept: application/vnd.github+json" \
      "https://api.github.com/orgs/$org/actions/runners?per_page=100" \
      | jq -r '.runners[] | "  \(.name)\t\(.status)\(if .busy then " (busy)" else "" end)"'
  done
fi
