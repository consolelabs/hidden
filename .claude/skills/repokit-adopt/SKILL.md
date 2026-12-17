---
name: repokit-adopt
description: Set up the Repokit harness in this repo and open the adoption PR. Use when asked to adopt, install, set up or stamp Repokit, or to bring this repo to team rules.
---

# Adopt the harness

Run from repo root. Never commit on `main`; deliver everything on one branch as one PR.

## 1. Check and install

```sh
repokit check
repokit init --dry-run
repokit init
```

`repokit init` creates `chore/adopt-repokit`, writes missing harness files without overwriting existing files, renders `.cursor/rules/repokit.mdc` from `AGENTS.md`, creates `kit.toml` `[repo]`, and prints manual items. Without the CLI, copy `harness/` from `consolelabs/repokit` preserving executable bits on `scripts/*.sh`, `.githooks/*`, and `_meta/next-id`, merge `.claude/settings.json` hooks, and render `.cursor/rules/repokit.mdc` with the 12-hex SHA-256 of `AGENTS.md`.

## 2. Fill repo-layer blanks

1. Enable hooks: `bash scripts/doctor.sh --fix` (or `repokit doctor --fix`).
2. `AGENTS.md` Commands table: fill real build, test, and lint commands verified in this repo, and mirror each active command in `scripts/check.sh`.
3. Protected paths (one-way doors): list hard-to-undo paths in both `AGENTS.md` (`| Door | Paths | Second yes |`) and `kit.toml` `[repo]` `protected_paths` (the older `door_paths` still loads) (MRG-04). Single-maintainer repos set `maintainers = ["<login>"]`.
4. `docs/team/OWNERS.md`: replace every `@TODO` with a real `@login` and add rows for any extra scripts or workflows (`bash scripts/check-owners.sh`).
5. Product paths: if using `CHANGELOG.md`, set `product_paths` in `kit.toml` `[repo]`; feature PRs add `changelog.d/` fragments and only a release PR edits `CHANGELOG.md` (REL-01).
6. Workflows: replace hosted `runs-on` labels with self-hosted labels on private repos (CI-02) and ensure each stack has a test job (CI-03, CI-04).
7. Re-run `repokit init` after editing `AGENTS.md` so `.cursor/rules/repokit.mdc` hash stays in sync (BLD-08).
8. Fill team-owned docs where known (`docs/product/DIRECTION.md`, `docs/SYSTEM-DESIGN.md`, `docs/team/release.md`, `docs/team/digest.md`, `docs/product/design/README.md`); list unknown items under Bookkeeping.

## 3. Verify and open PR

```sh
repokit check
CHECK_PR_BODY=$'no-proof: initial repokit adoption harness\nno-board-row: fresh adoption, no board row exists' bash scripts/check.sh
CHECK_PR_BODY=$'no-proof: initial repokit adoption harness\nno-board-row: fresh adoption, no board row exists' git push -u origin chore/adopt-repokit
gh pr create --title "chore: adopt the repokit harness" --body-file <file>
```

Use `.github/pull_request_template.md` sections and include `no-proof:` and `no-board-row:` (10+ char reasons) in the PR body. Do not merge yourself: harness changes require human review and `--allow-harness-change=<head sha>` (MRG-06).
