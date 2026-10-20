# Operations

## Common changes

| I want to… | Do this |
|---|---|
| Add an org | Install the App on it (All repositories). Add a line to `runners.conf`, then `sudo ./install.sh`. |
| More parallel jobs for an org | Raise its count in `runners.conf`, then `sudo ./install.sh` |
| Remove a runner | Lower the count, then `sudo ./uninstall.sh <org> <n>` |
| Add a second machine | Same clone + `runners.conf` there. Its runners carry `ghrk` too, so the picker uses them with no workflow changes. |
| Onboard a repo | `tools/onboard-repo.sh <owner/repo> <app-id> <key.pem>`, then the `runs-on:` change |
| New repos by default | Put `examples/ci-caller.yml` in the org's `.github` repo under `workflow-templates/` |

## Per-repo override: `GHRK_MODE`

A repo variable read by callers (`vars.GHRK_MODE || 'auto'`):

- `auto`: the default. Self-hosted if one is online, hosted otherwise.
- `hosted`: always GitHub-hosted. Use it to take the machine out of rotation for this repo.
- `self-hosted`: skip the check entirely. The picker job itself also runs
  self-hosted. **Use this when the org's hosted minutes are exhausted**: in
  `auto` the picker job needs a hosted runner, and with zero minutes it can't
  start at all.

## How the picker decides

In order. The first match wins, and every outcome is written to the run summary.

1. `mode` forced → that
2. Event says the repo is public → hosted
3. No `GHRK_APP_*` secrets → hosted
4. App can't sign, isn't installed, or the API fails → hosted
5. API says the repo isn't private → hosted
6. An **online** runner in the org has every label in `labels` → self-hosted.
   Busy runners count: the job queues behind them instead of paying for hosted.
7. Otherwise → hosted

## Caveats

- **Arm64.** Node, Python, Go, Supabase CLI and Playwright Chromium are fine.
  Docker-image actions built only for amd64 fail. Google Chrome has no arm64
  Linux build, so tools like Lighthouse need `CHROME_PATH` pointed at
  Playwright's Chromium.
- **Persistent runners.** Workspaces and caches survive between jobs. That's
  fine for your own private repos, but jobs must not assume a clean machine.
  Watch disk with `status.sh`.
- **Updates.** Runners update themselves. `install.sh` only downloads a version
  for runners it's creating.
- **Billing.** Self-hosted minutes don't appear in GitHub's billing usage.
  GitHub postponed a planned $0.002/min fee for self-hosted runners on
  private repos. Re-check if that changes.

## Troubleshooting

| Symptom | Look at |
|---|---|
| Summary says hosted, but the machine is up | The reason line in the summary. Usually missing secrets, the App not installed on All repositories, or the service is down (`status.sh`). |
| Jobs stay queued | A runner went down after the pick. Restart it, or set `GHRK_MODE=hosted`. |
| Runner offline in GitHub | `journalctl -u 'actions.runner.<org>.*' -n 100` |
| Picker never starts | Org is out of hosted minutes. Set `GHRK_MODE=self-hosted`. |
