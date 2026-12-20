# Onboarding

For a new contributor. This page gets you from a fresh clone to green local checks and your first PR.

## Prerequisites

Tools required for building and running local verification checks:

| Tool | Why | Check |
|---|---|---|
| `git`, `bash`, `gh` | Branching, local harness checks, and PR workflow | `bash scripts/doctor.sh` |
| Xcode (macOS) | Building and running `HiddenBarTests` | `xcodebuild -version` |

## First hour

Run the local checks from the repo root on a fresh clone:

```sh
bash scripts/doctor.sh --fix
bash scripts/check.sh
scripts/test.sh --unit-only
```

Live Mac hosts only run non-app-hosted unit tests (`scripts/test.sh --unit-only`). App-hosted `HiddenTests` run in GitHub CI or inside a Lume VM (`scripts/test.sh --allow-app-host`).

## Architecture map

See `docs/SYSTEM-DESIGN.md` for the system overview and `docs/decisions/README.md` for decision records.

| Component | Directory | What it does |
|---|---|---|
| App source | `hidden/` | Menu bar visibility engine, preferences, updates, and localization |
| Unit tests | `HiddenBarTests/` | Non-app-hosted logic and layout tests safe on any Mac |
| App-hosted tests | `HiddenTests/` | Tests hosted inside `Hidden Bar.app` (CI or Lume VM only) |
| Scripts & harness | `scripts/` | Build, release, and Repokit PR check scripts |

## Before your first PR

1. Read `AGENTS.md` (the rules) and `docs/team/TEAM-WORKFLOW.md` (the reasons behind each rule).
2. Run `bash scripts/check.sh` before every push.
3. For any behavior change, add a proof file under `docs/verification/<slug>.md` (see `docs/verification/README.md`).
