# Proof of done: repokit PR harness workflow (M2 enforced) and manual spacing workaround

## Green run

### 1. Repokit compliance check

Command: `repokit check --profile public-app .`
Exit: 0
Output:
```
Level: M2 enforced
Controls: 32 of 32 pass (profile public-app)

Stage       Pass  Missing
S1 Design   2/2   -
S2 Plan     2/2   -
S3 Build    8/8   -
S4 Verify   5/5   -
S5 Merge    5/5   -
S6 CI       6/6   -
S7 Release  4/4   -

Checked by doctor, not here (needs GitHub): CI-09. Run: repokit doctor --repo

Next: nothing to do
```
Verdict: PASS (32/32 controls pass, 0 warnings, Level `M2 enforced`).

### 2. Repokit doctor (GitHub event policy and runners)

Command: `repokit doctor --repo .`
Exit: 0 (repokit and ci parts ok; kit adoption is separate)
Output:
```
repokit  ok       M2 enforced, 32 of 32 pass
ci       ok       public; Actions event policy allows pull_request_target for .github/workflows/repokit.yml; trust open (derived)
                  runs-on: .github/workflows/ci.yml: xcode-27, ubuntu-24.04; .github/workflows/pr-proof.yml: ubuntu-24.04; .github/workflows/repokit.yml: ubuntu-24.04
```
Verdict: PASS

### 3. Local security, tenant-leak, and ownership gates

Command: `bash scripts/secret-scan.sh && bash scripts/check-no-tenant-leak.sh && bash scripts/check-owners.sh`
Exit: 0
Output:
```
secret-scan: 515 tracked files, no secret found
check-no-tenant-leak: PASS (507 tracked files, 0 leaks)
owners: 49 paths, all have a row
```
Verdict: PASS

## Negative control

Temporarily moved `.github/workflows/repokit.yml` out of the working tree and ran `repokit check --profile public-app .` to verify the compliance level drops back to `M1 readable` with `BLD-06`, `CI-01`, and `CI-05` missing, then restored it.

Command: `repokit check --profile public-app .` (with `.github/workflows/repokit.yml` removed)
Exit: 0
Output:
```
Level: M1 readable
Controls: 29 of 32 pass (profile public-app)

Stage       Pass  Missing
S1 Design   2/2   -
S2 Plan     2/2   -
S3 Build    7/8   BLD-06
S4 Verify   5/5   -
S5 Merge    5/5   -
S6 CI       4/6   CI-01 CI-05
S7 Release  4/4   -
```
Verdict: RED (as expected: removing `.github/workflows/repokit.yml` drops compliance from `M2 enforced` 32/32 to `M1 readable` 29/32).

Restored `.github/workflows/repokit.yml` and re-ran `repokit check --profile public-app .`:

Command: `repokit check --profile public-app .`
Exit: 0
Output:
```
Level: M2 enforced
Controls: 32 of 32 pass (profile public-app)
```
Verdict: PASS
