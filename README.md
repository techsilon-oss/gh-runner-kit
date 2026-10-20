# gh-runner-kit

Self-hosted GitHub Actions runners on your own machines (a Raspberry Pi 5 to
start), with **automatic fallback to GitHub-hosted runners** when they're off.

Built for a single developer with several GitHub Free orgs: each org has its
own 2,000 hosted minutes, and the busiest one runs out first.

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

- **Machines** (`runner/`): one script, driven by `runners.conf`, installs N
  runners per org as systemd services under `/opt/actions-runner/<org>/runner-<n>/`.
  Re-running it only adds what's missing. Works on arm64 and x64 Linux.
- **Picker** (`.github/workflows/pick-runner.yml`): a reusable workflow. It
  asks GitHub, via a read-only GitHub App, whether a suitable runner is online.
  It fails open to hosted on any doubt, so CI never sits queued for a dead machine.
- **Repos** (`tools/onboard-repo.sh`, `examples/ci-caller.yml`): two repo
  secrets plus a `runs-on:` change per repo.

The picker job itself costs about 1 hosted minute per workflow run, because
GitHub rounds every job up to a whole minute. That's the price of automatic
fallback.

## Docs

- [docs/setup.md](docs/setup.md): first-time setup (machine, GitHub App, first repo)
- [docs/operations.md](docs/operations.md): add an org, repo or machine; overrides; troubleshooting; caveats

## Rules that keep this safe

1. **Never let public repos use self-hosted runners.** Anyone can open a PR and run code on your machine. The picker refuses public repos, and org runner groups block them by default. Keep it that way.
2. **Secrets stay out of this repo.** It's public. App keys live only in each private repo's secrets and on your machine.
3. **Org-level secrets/variables don't reach private repos on GitHub Free.** That's why everything is per repo.

## License

MIT
