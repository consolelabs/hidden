---
name: live-host-test-boundary
description: App-hosted HiddenTests launch Hidden Bar.app on the desktop; live hosts run scripts/test.sh --unit-only, HiddenTests run only in a Lume VM or CI.
---

`HiddenTests` sets `TEST_HOST` to `Hidden Bar.app`, launching a second app on the live desktop (extra menu bar icon, permission prompts, shared `UserDefaults`). `HiddenBarTests` has no host and is safe.

- Live Mac host: `scripts/test.sh --unit-only` (`HiddenBarTests` only, both schemes, never launches the app).
- App-hosted `HiddenTests` and UI/VNC checks: only inside a Lume VM (`hb-macos2721` or `hb-macos274`) with `scripts/test.sh --allow-app-host`, or in GitHub CI.
- `scripts/test.sh` fails closed (exit 2 before `xcodebuild`) unless `CI=true`, `--unit-only`, or `--allow-app-host` / `HIDDEN_ALLOW_APP_HOST_TESTS=1` is passed.
- Never pass `CI=true` or the opt-in on a live host, and never hand-run `xcodebuild test` with `-only-testing:HiddenTests`.

**Why:** running `scripts/test.sh` bare on a live desktop popped a permission dialog.
**How to apply:** use `--unit-only` locally; leave `HiddenTests` coverage to CI or a VM.
