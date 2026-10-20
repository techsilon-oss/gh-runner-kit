# First-time setup

Order matters: machine → GitHub App → test repo → real repos.

## 1. The machine (Raspberry Pi 5 / any Linux box)

Requirements: 64-bit Linux (arm64 or x64), systemd, `sudo`, and about 10 GB
free disk per org for workspaces and caches.

```bash
sudo apt-get update && sudo apt-get install -y git curl jq
git clone https://github.com/techsilon-oss/gh-runner-kit.git ~/gh-runner-kit
cd ~/gh-runner-kit/runner
cp runners.conf.example runners.conf     # edit: which orgs, how many runners
sudo ./install.sh                        # asks for a registration token per org
sudo ./status.sh
```

**Registration tokens** are valid for one hour, and one token covers every
runner in that org. Either paste one when asked (the script prints the URL), or
let the script fetch them:

```bash
sudo GH_ADMIN_TOKEN=<token with admin:org> ./install.sh
```

That token is only needed while installing. Don't store it on the machine.

What you get:

```
/opt/actions-runner/
├─ .cache/                        verified runner tarballs
├─ _toolcache/                    shared Node/Python versions (all runners)
└─ <org>/runner-<n>/              one runner = one systemd service
     └─ _work/                    job workspaces
```

Runners run as the unprivileged `ghrunner` user, named `<hostname>-<org>-<n>`,
with the labels `self-hosted, Linux, ARM64|X64, ghrk, ghrk-<hostname>`.

Check each org at `https://github.com/organizations/<org>/settings/actions/runners`.
The runners should show **Idle**.

### Job dependencies (once per machine)

GitHub-hosted images ship with many tools preinstalled. Your machine doesn't,
so install what your workflows assume. For Node + Playwright projects:

```bash
sudo npx -y playwright install-deps chromium   # OS libraries; the browser
                                               # itself is installed per job
```

Workflows that run `playwright install --with-deps` call `sudo apt-get`.
Either install the dependencies here and drop `--with-deps` on self-hosted, or
grant `ghrunner` passwordless sudo for `apt-get` only. The first option is safer.

## 2. The picker's GitHub App (once)

The picker needs to know whether a runner is online. A workflow's default token
can't see that, so a GitHub App with a single read-only permission does it.

1. **Create:** go to <https://github.com/settings/apps/new> (owned by your account).
   - Name: anything unique, e.g. `ghrk-picker-<you>`
   - Homepage URL: this repo
   - Webhook: **uncheck Active**
   - Permissions: **Organization → Self-hosted runners → Read-only**. Nothing else. (*Metadata: read* is added automatically; the picker uses it to confirm the repo is private.)
   - Where can it be installed: **Any account**. This is needed to install one App on several orgs. It only grants *you* read access to runners in orgs that install it, never the reverse.
2. **Note the App ID.** Generate a **private key**, which downloads a `.pem`.
   Keep the file somewhere private. It's what goes into repo secrets.
3. **Install:** App page → Install App → pick the org → **All repositories**.
   Repeat for each org that has runners.

## 3. Prove it in a throwaway private repo

1. Create a private repo in the org, e.g. `<org>/ghrk-sandbox`.
2. `tools/onboard-repo.sh <org>/ghrk-sandbox <app-id> <key.pem>`
3. Add `examples/ci-caller.yml`. Point `uses:` at `@main` until a `v1` tag exists, and swap the npm steps for `run: uname -a`.
4. Push and check the run summary: it should say **Runner: self-hosted** and list the runner.
5. Run `sudo systemctl stop 'actions.runner.<org>.*'` on the machine. Re-run: the summary should say **hosted**.
6. Start the services again, then delete the sandbox repo.

## 4. Real repos

Per private repo: `tools/onboard-repo.sh`, then change each job's `runs-on:`
as in `examples/ci-caller.yml`. Public repos stay on `ubuntu-latest`.
