# AGENTS.md

Single home of rules for `consolelabs/hidden` (BLD-01). Rationale: `docs/team/TEAM-WORKFLOW.md`; contributor guide: `CONTRIBUTING.md` (BLD-09); license: `LICENSE` (REL-05). Cursor rules `.cursor/rules/repokit.mdc` mirror this file (BLD-08); edit only `AGENTS.md`.

## Commands

Run `bash scripts/check.sh` before every push (VER-01), and `scripts/test.sh` on macOS when changing Swift or Xcode files. Enable git hooks once per clone: `bash scripts/doctor.sh --fix` (BLD-07).

| Area | Run | When |
|---|---|---|
| Build & Test (all) | `scripts/test.sh` | Before pushing Swift or Xcode changes |
| Test (Direct) | `scripts/test.sh --scheme direct` | Iterating on direct-build features |
| Test (App Store) | `scripts/test.sh --scheme appstore` | Checking sandboxed App Store build |
| Repo gates | `bash scripts/check.sh` | Before every push |

## Branch, commit, and PR shape

- Default branch is `develop`. Never commit on or push directly to `develop` (BLD-03); use `<type>/<short-slug>` (`agent-guard.sh` and `.githooks/` enforce this).
- PR title: conventional commit `type(scope): subject`, <=72 chars (MRG-02). Use `.github/pull_request_template.md` sections: What, Demo, Proof, Bookkeeping (MRG-01).
- No em/en dashes (U+2014/U+2013) in added lines. Keep rule IDs mirrored with `docs/team/TEAM-WORKFLOW.md` (BLD-02).
- Work comes from GitHub issues using `.github/ISSUE_TEMPLATE/task.yml` (PLAN-01). Link work (PLAN-04): `Closes #<n>` or `no-board-row: <reason, 10+ chars>`.
- Non-doc changes need `docs/verification/<slug>.md` (VER-02, VER-03) with `Exit:`, non-empty `Output:`, `Verdict: RED`, and `"negative control"` (`bash scripts/negctl.sh`), or `no-proof: <reason, 10+ chars>` (VER-05). Keep evidence in the PR (VER-04).
- UI changes must pass `PR proof` (`scripts/pr-proof-check.sh`): light/dark screenshots (and one non-English locale for text changes) or tick "This PR changes nothing users see". Add new strings to every locale (`LocaleCoverageTests`).
- Changes under `product_paths` in `kit.toml` need a tagged bullet (`- tag: summary`) under `## [Unreleased]` in `CHANGELOG.md` (REL-01, REL-02) or `no-changelog: <reason, 10+ chars>`.
- `bash scripts/secret-scan.sh` and `bash scripts/check-no-tenant-leak.sh` run on every PR (BLD-06); mark false positives inline with `secret-scan: allow <reason>` or `tenant-leak: allow <reason>`.

## Merge and one-way doors

- Only a maintainer merges (`maintainers` in `kit.toml`), with `bash scripts/pr-merge.sh [--wait] <n>` (MRG-03); harness paths require `--allow-harness-change=<head sha>` (MRG-06). `develop` is protected (MRG-05); outside PRs need maintainer approval.
- Door changes require `One-way door: <door>. Second yes: #<login>` and head approval (MRG-04); a sole-maintainer repo needs no `Second yes:` line. Keep doors in sync with `kit.toml` `door_paths`.

| Door | Paths | Second yes |
|---|---|---|
| Build, signing, entitlements, plist | `Hidden Bar.xcodeproj/`, `hidden/Hidden.entitlements`, `hidden/Hidden-Direct.entitlements`, `hidden/Info.plist`, `hidden/Info-Direct.plist` | `@tieubao` |
| App Store metadata | `docs/appstore/` | `@tieubao` |
| Repo harness & gates | `scripts/`, `.github/`, `.githooks/`, `.claude/`, `.repokit/`, `.cursor/rules/`, `.gitattributes`, `kit.toml` | Head sha at merge (MRG-06) |

## CI

- PR shape runs in `.github/workflows/repokit.yml` on `pull_request_target` once enabled (CI-01): base-branch scripts check fork PRs without executing PR code.
- `.github/workflows/ci.yml` tests both Xcode schemes via `scripts/test.sh` on GitHub-hosted runners only (CI-03, CI-09): fork PRs never reach owned hardware.
- Every script and workflow needs an owner row in `docs/team/OWNERS.md` (`bash scripts/check-owners.sh`, CI-05).

## Playbooks, docs, and lessons

- Project skills in `.claude/skills/`: `ship-pr`, `write-proof`, `ui-change`, `repokit-adopt`, `repokit-check` (BLD-05).
- Lessons index: `.claude/memory/MEMORY.md`, printed at session start by `scripts/agent-lessons.sh` (BLD-04).
- Repo docs: `docs/SYSTEM-DESIGN.md` (DSN-01), `docs/ARCHITECTURE.md`, `docs/product/design/guideline.md` (DSN-02), `docs/team/release.md` (REL-04), `docs/RUNBOOK.md`.

## Never

- Never commit secrets, keys, signing certs, or local machine paths. Ask a maintainer before touching access.
- Never add a step to `.github/workflows/repokit.yml` that runs a file from a PR head.
