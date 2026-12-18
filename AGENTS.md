# AGENTS.md

Single home of rules (BLD-01). Why: `docs/team/TEAM-WORKFLOW.md`; guide: `CONTRIBUTING.md` (BLD-09); license: `LICENSE` (REL-05). `.cursor/rules/repokit.mdc` mirrors this file (BLD-08); edit only `AGENTS.md`.

## Commands

Run `bash scripts/check.sh` before pushing (VER-01), and `scripts/test.sh --unit-only` on macOS for Swift/Xcode edits (`HiddenBarTests` only). Enable hooks once: `bash scripts/doctor.sh --fix` (BLD-07).

| Area | Run | When |
|---|---|---|
| Unit tests | `scripts/test.sh --unit-only` | Before pushing Swift/Xcode edits; no app launch |
| One scheme | `scripts/test.sh --unit-only --scheme direct\|appstore` | Iterating on one scheme |
| App tests | `scripts/test.sh --allow-app-host` | Lume VM (`hb-macos2721`/`hb-macos274`) or CI |
| Repo gates | `bash scripts/check.sh` | Before every push |

## Branch, commit, and PR shape

- Default branch is `develop`. Never commit/push on `develop` (BLD-03); use `<type>/<short-slug>`.
- PR title: `type(scope): subject`, <=72 chars (MRG-02). `.github/pull_request_template.md`: What, Demo, Proof, Bookkeeping (MRG-01).
- No em/en dashes (U+2014/U+2013) in added lines. Keep rule IDs mirrored with `docs/team/TEAM-WORKFLOW.md`.
- Issues use `.github/ISSUE_TEMPLATE/task.yml` (PLAN-01). Link work (PLAN-04): `Closes #<n>` or `no-board-row: <reason, 10+ chars>`.
- Behavior edits need `docs/verification/<slug>.md` (VER-02, VER-03) with `Exit:`, non-empty `Output:`, `Verdict: RED`, `"negative control"` (`bash scripts/negative-control.sh`), or `no-proof: <reason, 10+ chars>` (VER-05). Keep evidence in PR (VER-04).
- UI edits must pass `scripts/pr-proof-check.sh` (light/dark shots, non-English locale if text changed) or tick "This PR changes nothing users see". Add new strings to all locales (`LocaleCoverageTests`).
- Feature PRs never edit `CHANGELOG.md`; add a `changelog.d/<slug>.md` fragment (`- tag: summary`) when a `changelog_paths` change is user-facing (advisory; REL-01, REL-02). Only release PRs edit `CHANGELOG.md`.
- `scripts/secret-scan.sh` and `scripts/check-no-private-data.sh` run per PR (BLD-06); allow false positives via `secret-scan: allow <reason>` or `private-data: allow <reason>`.

## Merge and protected paths

- Maintainers (`maintainers` in `kit.toml`) merge via `bash scripts/pr-merge.sh [--wait] <n>` (MRG-03); harness edits add `--allow-harness-change=<head sha>` (MRG-06). `develop` is protected (MRG-05); outside PRs need approval.
- Protected paths need `Protected path: <name>. Second approver: #<login>` (or `One-way door: <door>. Second yes: #<login>`) and head approval (MRG-04); a sole maintainer needs no second approver. Sync with `kit.toml` `protected_paths`.

| Door | Paths | Second yes |
|---|---|---|
| Build, signing, entitlements, plist | `Hidden Bar.xcodeproj/`, `hidden/Hidden.entitlements`, `hidden/Hidden-Direct.entitlements`, `hidden/Info.plist`, `hidden/Info-Direct.plist` | `@tieubao` |
| App Store metadata | `docs/appstore/` | `@tieubao` |
| Repo harness & gates | `scripts/`, `.github/`, `.githooks/`, `.claude/`, `.codex/`, `.gemini/`, `.repokit/`, `.cursor/rules/`, `.gitattributes`, `kit.toml` | Head sha at merge (MRG-06) |

## CI, skills, docs, and lessons

- `.github/workflows/repokit.yml` runs `pr-checks` on `pull_request_target` (CI-01) using base scripts only. `.github/workflows/ci.yml` runs both schemes on GitHub-hosted runners only (CI-03, CI-09).
- Every script and workflow needs an owner in `docs/team/OWNERS.md` (`bash scripts/check-owners.sh`, CI-05).
- Skills in `.claude/skills/`: `ship-pr`, `write-proof`, `ui-change`, `repokit-adopt`, `repokit-check` (BLD-05).
- Lessons: local `.claude/memory/MEMORY.md` via `scripts/agent-lessons.sh` (BLD-04); team rules live in this file. Docs: `docs/SYSTEM-DESIGN.md` (DSN-01), `docs/ARCHITECTURE.md`, `docs/product/design/guideline.md` (DSN-02), `docs/team/release.md` (REL-04), `docs/RUNBOOK.md`.

## Host test boundary

- App-hosted `HiddenTests` and launching `Hidden Bar.app` never run on a live host such as the Mini. They start a second Hidden Bar on the desktop (extra menu bar icon, permission prompts, shared `UserDefaults`).
- Only `HiddenBarTests` may run on a live host: `scripts/test.sh --unit-only` (both schemes, never launches the app).
- UI checks and app-hosted `HiddenTests` run in a Lume VM (`hb-macos2721`/`hb-macos274`) with `scripts/test.sh --allow-app-host`, or in CI.
- `scripts/test.sh` exits 2 before `xcodebuild` unless `CI=true`, `--unit-only`, or the opt-in is set. Never pass `CI=true` or `HIDDEN_ALLOW_APP_HOST_TESTS=1` on a live host. Never hand-run `xcodebuild test` with `-only-testing:HiddenTests`.

## Never

- Never commit secrets, keys, certs, or local paths; ask a maintainer before touching access.
- Never run app-hosted `HiddenTests` or launch `Hidden Bar.app` on a live host (VER-01): run `HiddenTests` and UI/VNC checks only in a Lume VM (`hb-macos2721`/`hb-macos274`) with `--allow-app-host`, or in CI. `scripts/test.sh` exits 2 before `xcodebuild` unless `CI=true`, `--unit-only`, or opt-in is set; never pass `CI=true` or `HIDDEN_ALLOW_APP_HOST_TESTS=1` on a live host.
- Never add a `.github/workflows/repokit.yml` step running PR-head files.
