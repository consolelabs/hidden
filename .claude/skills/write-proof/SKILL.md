---
name: write-proof
description: Write the verification proof file a behavior change owes (VER-02, VER-03). Covers Command, Exit, Output, Verdict blocks and the negative control via scripts/negative-control.sh.
---

# Write a proof

Run from repo root. Full guide: `docs/verification/README.md`.

## 1. Check scope and commit first

Non-doc file changes owe `docs/verification/<slug>.md` (one file per PR). No-behavior edits (comments, renames, formatting) use PR body line `no-proof: <reason, 10+ chars>` instead (VER-05). Commit your code and tests first so `negative-control.sh` can restore cleanly with git.

## 2. Record green run and negative control

Start `docs/verification/<slug>.md` with `# Verification: <what changed>` and a short summary.

Include a real green run block:
```
Command: <exact command>
Exit: 0
Output:
<real command output>
Verdict: PASS
```

Generate the negative control block with:
```sh
bash scripts/negative-control.sh "<test command>" "<command that breaks one thing>"
```
Paste its output under a `## Negative control` heading (must contain `Exit:`, `Output:` followed by a non-empty line, `Verdict: RED`, and `"negative control"`). If the test stays green under mutation, strengthen the test first.

## 3. Finish and verify

Add a short `## Not proven` section (plus `## Rollback` for stateful changes), commit the proof file, and run `bash scripts/check.sh` to verify `pr-shape` passes.
