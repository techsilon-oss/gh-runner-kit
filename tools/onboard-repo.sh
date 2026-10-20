#!/usr/bin/env bash
# Give a private repo the picker's GitHub App credentials (repo secrets — on
# GitHub Free, org secrets never reach private repos). Run from your dev machine
# with `gh` logged in; nothing is sent anywhere except that repo's secrets.
#
#   tools/onboard-repo.sh <owner/repo> <app-id> <path/to/app-private-key.pem>
set -euo pipefail

repo="${1:?usage: onboard-repo.sh <owner/repo> <app-id> <key.pem>}"
app_id="${2:?app id}"; key="${3:?private key file}"
[ -f "$key" ] || { echo "no such key file: $key" >&2; exit 1; }

vis=$(gh repo view "$repo" --json visibility --jq .visibility)
if [ "$vis" != PRIVATE ]; then
  echo "$repo is $vis — public repos stay on GitHub-hosted runners; not onboarding." >&2
  exit 1
fi

gh secret set GHRK_APP_ID  -R "$repo" --body "$app_id"
gh secret set GHRK_APP_KEY -R "$repo" < "$key"
echo "onboarded $repo — now point its jobs at the picker (examples/ci-caller.yml)"
