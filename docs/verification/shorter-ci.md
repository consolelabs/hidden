# Verification: one scheme by hand, no builds on drafts

`.github/workflows/ci.yml` only. A run by hand can build one scheme. Its last job then has another name, so it never counts as the required check. A draft pull request gets no builds; its required check fails, because `scripts/ci-summary.sh` refuses "code changed, builds skipped". No test, script or runner changed.

## Green run

```text
Command: bash scripts/test-ci-summary.sh
Exit: 0
Output:
  PASS  verdict, code changed, but the builds were skipped
  (lines cut)
  failures: 0
Verdict: PASS
```

## Negative control

Broke the verdict so that it passes when the builds did not succeed, the thing a draft relies on.

```text
Command: bash scripts/negative-control.sh "bash scripts/test-ci-summary.sh" "sed -i.bak 's|^true/\*) fail .*|true/*) pass \"broken\" ;;|' scripts/ci-summary.sh && rm scripts/ci-summary.sh.bak"
Exit: 0
Output:
  failures: 3   (the run with the break, exit 1)
  failures: 0   (the run after the restore, exit 0)
Verdict: RED, as expected
```

## Not proven

- The workflow expressions cannot run on a local machine. The live runs (draft, one scheme by hand, ready) are listed in the pull request.
- A run by hand with `both` or `direct` was not started.
- `actionlint` reports two findings in `ci.yml` on lines this change does not touch (the label `xcode-27`, and `ls | grep`).
