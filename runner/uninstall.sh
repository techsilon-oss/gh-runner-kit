#!/usr/bin/env bash
# Remove one runner: stop + remove its service, deregister it from GitHub,
# delete its directory. Lower the count in runners.conf too, or install.sh
# will recreate it.
#
#   sudo ./uninstall.sh <org> <n>
#   sudo ./uninstall.sh <org> <n> --local-only   # GitHub unreachable / token lost;
#                                                # delete the stale entry in the org's
#                                                # runner settings yourself (GitHub also
#                                                # auto-removes runners offline 14 days)
set -euo pipefail
# shellcheck source=runner/lib.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"

require_root
org="${1:?usage: uninstall.sh <org> <n> [--local-only]}"; n="${2:?runner number}"
dir=$(runner_dir "$org" "$n"); name=$(runner_name "$org" "$n")
[ -d "$dir" ] || die "no runner at $dir"

info "$name: stopping service"
(cd "$dir" && { [ -z "$(service_of "$dir")" ] || { ./svc.sh stop; ./svc.sh uninstall; }; })

if [ "${3:-}" != --local-only ] && [ -f "$dir/.runner" ]; then
  info "$name: deregistering from github.com/$org"
  org_token "$org" remove
  sudo -u "$GHRK_USER" "$dir/config.sh" remove --token "$GHRK_TOKEN"
fi

rm -rf "$dir"
rmdir --ignore-fail-on-non-empty "$GHRK_BASE/$org"
info "$name: removed"
