# gh-runner-kit

gh-runner-kit runs your private repos' GitHub Actions jobs on your own Linux machines, and moves each job to a GitHub-hosted runner when your machines are off.

It is built for one developer with several GitHub Free orgs. Each org has its own hosted minutes, and the busiest org runs out first.

## What you get

- **Your private repos' jobs run on your own machine**, such as a Raspberry Pi 5 or any 64-bit Linux box (arm64 or x64). Those jobs use no hosted minutes; only the short picker job does.
- **A job runs on a GitHub-hosted runner when your machine is off.** The picker checks first, so CI does not wait in a queue for a machine that is not there.
- **The run summary says where the job ran, and why.** For example, **Runner: hosted**, with the reason "GHRK_APP_ID / GHRK_APP_KEY not set on this repo".
- **Public repos never reach your machine.** The picker sends every public repo to a GitHub-hosted runner.
- **One file per machine sets the runners.** `runners.conf` lists the orgs and how many runners each gets. Run `install.sh` again and it adds only what is missing.

## Quick start

On the Linux machine, in a terminal:

```bash
git clone https://github.com/techsilon-oss/gh-runner-kit.git ~/gh-runner-kit && cd ~/gh-runner-kit/runner
cp runners.conf.example runners.conf     # then add your orgs to runners.conf
sudo ./install.sh
```

`install.sh` asks for a registration token for each org and prints the page to get it from. Then create the picker's GitHub App and connect your first repo: [First-time setup](docs/setup.md) has every step.

## What it does on your machine

| | |
|---|---|
| **Reads** | `runner/runners.conf`. `GH_ADMIN_TOKEN` from the environment, if you set it |
| **Writes** | Everything under `/opt/actions-runner/`: the runner downloads (`.cache/`), a shared tool cache (`_toolcache/`) and one folder per runner (`<org>/runner-<n>/`). A system user, `ghrunner`, that runs the jobs. One systemd service per runner. The OS packages the runner needs, through the runner's own `installdependencies.sh` |
| **Network** | `install.sh` asks the GitHub API for the latest runner release, downloads it from GitHub, and checks its SHA-256. Each runner registers with `github.com/<org>`, then connects to GitHub to take jobs. With `GH_ADMIN_TOKEN`, `install.sh` and `uninstall.sh` get the registration and remove tokens from the GitHub API, and `status.sh` lists the org's runners. `tools/onboard-repo.sh` reads the repo's visibility and sets two repo secrets, with `gh`. The picker, in GitHub Actions, calls the GitHub API with the App's token |
| **Never** | Stores `GH_ADMIN_TOKEN`. Removes a runner you did not ask it to remove: `install.sh` reports extra runners, and only `uninstall.sh` removes one. Sends a public repo's job to your machine. Keeps a secret in this repo |
| **Depends on** | On the machine: 64-bit Linux, systemd, `sudo`, `git`, `curl`, `tar`, `sha256sum` and `jq`, and about 10 GB of free disk for each org. On your computer: `bash` and `gh`, logged in. On GitHub: a GitHub App with one permission, **Self-hosted runners: Read-only** |

**Pin a release.** No release is tagged yet. `examples/ci-caller.yml` points at `@v1`, which does not exist yet: until it does, use a commit SHA (or `@main`) in `uses:`:

```yaml
# example: pin the picker to a commit
uses: techsilon-oss/gh-runner-kit/.github/workflows/pick-runner.yml@<commit>
```

On the machine, run `git checkout <commit>` in `~/gh-runner-kit` before `install.sh`. To vendor the picker instead, copy `.github/workflows/pick-runner.yml` into your repo and call it as `./.github/workflows/pick-runner.yml`.

## Uninstall

In each repo that uses the picker:

1. Change each job's `runs-on:` back to `ubuntu-latest`, and delete the `runner` job.
2. Run `gh secret delete GHRK_APP_ID -R <owner/repo>`.
3. Run `gh secret delete GHRK_APP_KEY -R <owner/repo>`.

On the machine, for each runner:

1. Lower the org's count in `runners.conf`, or delete its line. If you skip this, `install.sh` makes the runner again.
2. Run `sudo ./uninstall.sh <org> <n>`. It stops the service, removes the runner from GitHub and deletes its folder.
3. If GitHub can't be reached, run `sudo ./uninstall.sh <org> <n> --local-only`, then delete the runner in the org's runner settings.

On GitHub, uninstall the picker's App from each org, then delete the App.

## How it works

```
 caller workflow (private repo in org X)
 ┌──────────────────────────────────────────────────────────────┐
 │ job "runner": uses pick-runner.yml  (ubuntu-latest, ~1 min)   │
 │   ├─ repo public?                       → hosted              │
 │   ├─ no App secrets / API error?        → hosted              │
 │   ├─ online runner in org X with labels │                     │
 │   │  [self-hosted, linux, ghrk]?        → self-hosted         │
 │   └─ otherwise                          → hosted              │
 │ job "build": runs-on: fromJSON(needs.runner.outputs.runs-on) │
 └──────────────────────────────────────────────────────────────┘
```

| Part | What it does | Where |
|---|---|---|
| **Machines** | `install.sh` reads `runners.conf` and installs that many runners for each org, as systemd services under `/opt/actions-runner/<org>/runner-<n>/`. `status.sh` shows each runner's service and disk use. `uninstall.sh` removes one runner | `runner/` |
| **Picker** | A reusable workflow. It asks GitHub, through a read-only GitHub App, whether a runner with the right labels is online. On any doubt, it picks a GitHub-hosted runner | `.github/workflows/pick-runner.yml` |
| **Repos** | `onboard-repo.sh` sets the App's two secrets on a private repo. The example workflow shows the `runs-on:` change | `tools/onboard-repo.sh`, `examples/ci-caller.yml` |
| **Override** | The repo variable `GHRK_MODE`: `auto` (the default), `hosted` or `self-hosted` | [Operations](docs/operations.md#per-repo-override-ghrk_mode) |

**What it costs.** The picker job takes about one hosted minute for each workflow run, because GitHub rounds every job up to a whole minute.

## Rules that keep this safe

1. **Never let a public repo use a self-hosted runner.** Anyone can open a pull request and run code on your machine. The picker refuses public repos, and an org's default runner group blocks them unless someone changes it. Keep it that way.
2. **Keep secrets out of this repo.** It is public. The App's key lives only in each private repo's secrets, and in a private place on your machine.
3. **Set secrets on each repo.** On GitHub Free, org secrets and variables don't reach private repos.

## Fix common problems

| If | Do this |
|---|---|
| The summary says hosted, but the machine is on | Read the reason line in the summary. If the secrets are missing, run `tools/onboard-repo.sh`. If the App can't see the repo, install it on **All repositories**. If a service is down, run `sudo ./status.sh` |
| The org has no hosted minutes left, and the picker never starts | Set the repo variable `GHRK_MODE` to `self-hosted` |
| Jobs stay queued | A runner went down after the pick. Restart it, or set `GHRK_MODE` to `hosted` |
| A runner shows offline in GitHub | Run `journalctl -u 'actions.runner.<org>.*' -n 100` on the machine |
| You want to take the machine out of use for one repo | Set the repo variable `GHRK_MODE` to `hosted` |

[Operations](docs/operations.md) has more: adding an org, a repo or a machine, and what to know about arm64, persistent runners, updates and billing.

## The kit family

These kits work alone. Each one solves one problem. [govkit](https://github.com/techsilon-oss/govkit) connects them when you use it.

| Kit | What you get | Use it alone | With govkit |
|---|---|---|---|
| [govkit](https://github.com/techsilon-oss/govkit) | Guardrails for a repo: a protected branch flow, a doc-sync check, a status report, a decision register, and session rules for Claude Code. | Yes. | It is the hub. |
| [release-gate-kit](https://github.com/techsilon-oss/release-gate-kit) | Your CI checks, run on your own machine when GitHub Actions can't run. It can post the result on the pull request. | Yes. Copy two files. | govkit installs a copy as its release-gate module. |
| [docs-kit](https://github.com/techsilon-oss/docs-kit) | One place for every doc. A test fails when a doc is in the wrong place. Moving a doc fixes every link to it. | Yes. | govkit finds `docs-kit.json`. `/govkit-doctor` reports whether docs-kit is installed, and its version. `/govkit-session` lists the waiting pins and the how-tos due for review. |
| [qa-kit](https://github.com/techsilon-oss/qa-kit) | A record for each feature and its test cases. A check fails when the code, the record and the tests disagree. Pre-release. | Yes. | Not connected yet ([govkit#65](https://github.com/techsilon-oss/govkit/issues/65)). |
| [gh-runner-kit](https://github.com/techsilon-oss/gh-runner-kit) | GitHub Actions jobs on your own machines. A job moves to a GitHub-hosted runner when yours are off. | Yes. | Not connected. It works with any private repo in a GitHub organization. |

## Docs

- [First-time setup](docs/setup.md): the machine, the GitHub App, a test repo, then your real repos.
- [Operations](docs/operations.md): add an org, a repo or a machine; overrides; how the picker decides; caveats; troubleshooting.

gh-runner-kit follows the [techsilon-oss kit standard](https://github.com/techsilon-oss/.github/blob/main/KIT-STANDARD.md).

## License

MIT. See [LICENSE](LICENSE).

---

Published by Techsilon LLC. Maintained by [@jisujit](https://github.com/jisujit). "gh-runner-kit" and "Techsilon" are trademarks of Techsilon LLC: see [TRADEMARKS](https://github.com/techsilon-oss/.github/blob/main/TRADEMARKS.md).
