# Proof of done: repokit public-app adoption and OSS hygiene

## Green run

### 1. Repokit compliance check

Command: `repokit check --profile public-app .`
Exit: 0
Output:
```
Level: M1 readable
warn: CI-07 pr-proof.yml: runs on every pull_request change, with no paths: or paths-ignore: filter and no `changes` job that the others need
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
Verdict: PASS (remaining 3 controls are workflow checks on `.github/workflows/repokit.yml`, deferred until `pull_request_target` event policy is enabled).

### 2. Local security and ownership gates

Command: `bash scripts/secret-scan.sh && bash scripts/check-no-tenant-leak.sh && bash scripts/check-owners.sh`
Exit: 0
Output:
```
secret-scan: 511 tracked files, no secret found
check-no-tenant-leak: PASS (503 tracked files, 0 leaks)
owners: 48 paths, all have a row
```
Verdict: PASS

## Negative control

Introduced a temporary synthetic macOS home path (synthetic non-allowlisted user under the macOS users root) into `docs/team/release.md` and ran `bash scripts/check-no-tenant-leak.sh` to verify the tenant-leak gate fails closed before reverting.

Command: `bash scripts/check-no-tenant-leak.sh`
Exit: 1
Output:
```
LEAK[home-path] docs/team/release.md:15
check-no-tenant-leak: FAILED (tenant leak detected; Fix: remove the leak, mark a false positive with 'tenant-leak: allow <reason>', or allowlist the path in .repokit/tenant-allowlist.txt)
```
Verdict: RED

Reverted `docs/team/release.md` and re-ran `bash scripts/check-no-tenant-leak.sh`:

Command: `bash scripts/check-no-tenant-leak.sh`
Exit: 0
Output:
```
check-no-tenant-leak: PASS (503 tracked files, 0 leaks)
```
Verdict: PASS
