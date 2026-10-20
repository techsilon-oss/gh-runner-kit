#!/usr/bin/env bash
# Make this machine's runners match runners.conf. Safe to re-run: runners that
# already exist are only checked (and restarted if their service is down);
# missing ones are downloaded, registered and installed as systemd services.
# Runners beyond a line's count are reported, never removed — use uninstall.sh.
#
#   sudo ./install.sh
#   sudo GH_ADMIN_TOKEN=... ./install.sh     # fetch registration tokens itself
set -euo pipefail
# shellcheck source=runner/lib.sh
source "$(dirname "$(readlink -f "$0")")/lib.sh"

require_root
for cmd in curl tar sha256sum jq systemctl; do
  command -v "$cmd" >/dev/null || die "missing '$cmd' (apt-get install -y curl jq)"
done

ARCH=$(runner_arch)
DEPS_DONE=""

ensure_user() {
  id "$GHRK_USER" &>/dev/null && return
  info "creating user $GHRK_USER"
  useradd --system --create-home --shell /bin/bash "$GHRK_USER"
}

# Downloads the latest runner once and checks it against the SHA-256 that
# GitHub publishes in the release notes. Sets TARBALL.
fetch_runner() {
  local rel ver sha
  rel=$(curl -fsSL https://api.github.com/repos/actions/runner/releases/latest)
  ver=$(jq -r '.tag_name | ltrimstr("v")' <<<"$rel")
  sha=$(jq -r '.body' <<<"$rel" \
        | grep -oP "(?<=<!-- BEGIN SHA linux-$ARCH -->)[0-9a-f]{64}" || true)
  [ -n "$sha" ] || die "no published SHA-256 for linux-$ARCH in runner v$ver"
  TARBALL="$GHRK_BASE/.cache/actions-runner-linux-$ARCH-$ver.tar.gz"
  mkdir -p "$GHRK_BASE/.cache"
  if [ ! -f "$TARBALL" ]; then
    info "downloading runner v$ver ($ARCH)"
    curl -fsSL -o "$TARBALL.part" \
      "https://github.com/actions/runner/releases/download/v$ver/actions-runner-linux-$ARCH-$ver.tar.gz"
    mv "$TARBALL.part" "$TARBALL"
  fi
  echo "$sha  $TARBALL" | sha256sum -c --quiet - || { rm -f "$TARBALL"; die "checksum mismatch"; }
}

ensure_runner() {
  local org="$1" n="$2" extra="$3" dir name unit labels
  dir=$(runner_dir "$org" "$n"); name=$(runner_name "$org" "$n")

  if [ -f "$dir/.runner" ]; then
    unit=$(service_of "$dir")
    if [ -n "$unit" ] && systemctl is-active --quiet "$unit"; then
      info "$name: ok"
    else
      warn "$name: configured but not running — (re)installing service"
      (cd "$dir" && { [ -n "$unit" ] || ./svc.sh install "$GHRK_USER"; } && ./svc.sh start)
    fi
    return
  fi

  info "$name: installing into $dir"
  [ -n "${TARBALL:-}" ] || fetch_runner
  mkdir -p "$dir"
  tar xzf "$TARBALL" -C "$dir"
  chown -R "$GHRK_USER:$GHRK_USER" "$GHRK_BASE/$org"

  # OS libraries the runner itself needs; apt is idempotent, once per run is plenty.
  if [ -z "$DEPS_DONE" ]; then "$dir/bin/installdependencies.sh" >/dev/null; DEPS_DONE=1; fi

  labels="$GHRK_LABEL,$GHRK_LABEL-$GHRK_HOST${extra:+,$extra}"
  org_token "$org" registration
  sudo -u "$GHRK_USER" "$dir/config.sh" --unattended \
    --url "https://github.com/$org" --token "$GHRK_TOKEN" \
    --name "$name" --labels "$labels" --work _work --replace

  # One shared tool cache, so setup-node etc. download each version once per machine.
  echo "RUNNER_TOOL_CACHE=$GHRK_BASE/_toolcache" >> "$dir/.env"

  (cd "$dir" && ./svc.sh install "$GHRK_USER" >/dev/null && ./svc.sh start >/dev/null)
  info "$name: running as $(service_of "$dir")"
}

report_extras() {
  local org="$1" count="$2" d n
  for d in "$GHRK_BASE/$org"/runner-*; do
    [ -d "$d" ] || continue
    n=${d##*/runner-}
    [ "$n" -le "$count" ] 2>/dev/null || \
      warn "$(runner_name "$org" "$n") is not in runners.conf — remove with: sudo ./uninstall.sh $org $n"
  done
}

ensure_user
mkdir -p "$GHRK_BASE/_toolcache"
chown "$GHRK_USER:$GHRK_USER" "$GHRK_BASE/_toolcache"

# fd 3, not stdin: config.sh / svc.sh / apt must not be able to eat conf lines.
while read -r org count extra <&3; do
  [[ "$count" =~ ^[0-9]+$ ]] || die "runners.conf: bad count for '$org': '$count'"
  for ((n = 1; n <= count; n++)); do ensure_runner "$org" "$n" "${extra:-}"; done
  report_extras "$org" "$count"
done 3< <(conf_lines)

info "done — check with: sudo ./status.sh"
