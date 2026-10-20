# Shared helpers for install.sh / uninstall.sh / status.sh. Sourced, not executed.
# shellcheck shell=bash
# shellcheck disable=SC2034  # variables here are consumed by the sourcing scripts

GHRK_BASE="${GHRK_BASE:-/opt/actions-runner}"      # all runners live under here
GHRK_USER="${GHRK_USER:-ghrunner}"                 # unprivileged user jobs run as
GHRK_HOST="${GHRK_HOST:-$(hostname -s)}"           # goes into runner names + a label
GHRK_LABEL="ghrk"                                  # the label the picker looks for
GHRK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GHRK_CONF="${GHRK_CONF:-$GHRK_DIR/runners.conf}"

die()  { echo "ERROR: $*" >&2; exit 1; }
info() { echo "==> $*"; }
warn() { echo "WARN: $*" >&2; }

require_root() { [ "$(id -u)" -eq 0 ] || die "run with sudo"; }

runner_arch() {
  case "$(uname -m)" in
    aarch64|arm64) echo arm64 ;;
    x86_64|amd64)  echo x64 ;;
    *) die "unsupported CPU: $(uname -m)" ;;
  esac
}

runner_dir()  { echo "$GHRK_BASE/$1/runner-$2"; }
runner_name() { echo "$GHRK_HOST-$1-$2"; }

# Unit name is written by svc.sh into <dir>/.service once installed.
service_of() { [ -f "$1/.service" ] && cat "$1/.service"; }

# Emits "org count extra-labels" for each non-comment line of runners.conf.
conf_lines() {
  [ -f "$GHRK_CONF" ] || die "missing $GHRK_CONF (copy runners.conf.example)"
  sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$GHRK_CONF"
}

# Short-lived token for registering or removing a runner in an org, left in
# $GHRK_TOKEN (not echoed: a $(...) subshell would lose the per-org cache, and
# one token covers every runner registered in that org within its hour).
#   kind = registration | remove
# Uses GH_ADMIN_TOKEN (needs admin:org / fine-grained "Self-hosted runners: write")
# when set; otherwise asks you to paste one from the org settings page.
declare -A _GHRK_TOKENS=()
org_token() {
  local org="$1" kind="$2" key="$1/$2" tok
  if [ -n "${_GHRK_TOKENS[$key]:-}" ]; then GHRK_TOKEN="${_GHRK_TOKENS[$key]}"; return; fi
  if [ -n "${GH_ADMIN_TOKEN:-}" ]; then
    tok=$(curl -fsSL -X POST \
      -H "Authorization: Bearer $GH_ADMIN_TOKEN" -H "Accept: application/vnd.github+json" \
      "https://api.github.com/orgs/$org/actions/runners/$kind-token" | jq -r .token) \
      || die "could not get a $kind token for $org (check GH_ADMIN_TOKEN scope)"
  else
    echo "Paste a runner $kind token for '$org'." >&2
    [ "$kind" = registration ] && \
      echo "  Get one at https://github.com/organizations/$org/settings/actions/runners/new" >&2
    read -rsp "  token: " tok </dev/tty; echo >&2
  fi
  if [ -z "$tok" ] || [ "$tok" = null ]; then die "empty $kind token for $org"; fi
  _GHRK_TOKENS[$key]="$tok"
  GHRK_TOKEN="$tok"
}
