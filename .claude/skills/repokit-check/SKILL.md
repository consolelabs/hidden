---
name: repokit-check
description: Check this repo against the Repokit harness and explain each gap. Use when asked what the repo is missing, what level it is at, why a rule ID fails, or to audit the harness.
---

# Check the harness

Read-only audit: do not edit files in this skill.

## 1. Run check

```sh
repokit check
repokit check --json
```

Levels:
- **M2 enforced:** every L3 and L4 control passes (L1/L2 gaps still appear as `warn:` lines; treat each as a to-do).
- **M1 readable:** every L1 control passes, some L3/L4 control fails.
- **M0 none:** both L1 and L3/L4 controls fail.

Without the `repokit` binary, inspect `registry/*.toml` and `harness/README.md` in `consolelabs/repokit`.

## 2. Report gaps and next command

Use `repokit check --json` to read each failing or warned control's ID, exact failure reason, and target file(s):
- Missing harness files: run `repokit init --dry-run`, then `repokit init` (or follow `repokit-adopt`).
- Existing file failing a check (for example `.claude/settings.json` missing a hook, blank Commands/OWNERS/doors): edit by hand because `init` never overwrites existing non-generated files.
- Stale `.cursor/rules/repokit.mdc` (BLD-08): edit `AGENTS.md` only and re-run `repokit init`.
- Hosted runners on a private repo (CI-02): replace `runs-on` labels with self-hosted labels by hand.

Report: current level, each missing or warned ID with its concrete reason and fix path, and the single next command to run.
