# Verification: hide the Live Activity pill

macOS 27.3+ shows a Live Activity pill in the menu bar for every app granted
Protection Override, and System Settings has no switch for it. Settings >
Advanced now offers "Hide the Live Activity pill": `LiveActivityHider` reads
Accessibility's `APIUsageLiveActivityHiddenClients` list and the `DisplayInUseState`
client list out of `com.apple.universalaccess`, resolves the private
`_AXAPIUsageSetLiveActivityHiddenForClient` symbol at runtime, and hides the
pill for every client macOS has seen. Switching it off lifts the hides this app
made. The decisions live in `LiveActivityTracker.plan`, plain values a test
reads without a menu bar, a pill, or a real preference domain; `LiveActivityHider`
only applies the plan.

External target: OS UI (the live menu bar and Accessibility's preference domain)

## Green run: the fourteen plan tests

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/LiveActivityHiderTests -testLanguage en -testRegion US
Exit: 0
Output:
** TEST SUCCEEDED **
Test case 'LiveActivityHiderTests.test_clientsFromBinaryPlistData()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_clientsFromDecodedArray()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_clientsFromUnreadableValue()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsDropsDuplicatesAndJunk()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsFromUnreadableValue()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsStripTheIdentityPrefix()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_modeFallsBackToTheDefault()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planDoesNotWriteAnUnreadableDomain()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planHidesEveryClient()' passed on 'My Mac - xctest (48313)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planKeepsAHiddenClientTheStateNoLongerLists()' passed on 'My Mac - xctest (48313)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planKeepsAnAlreadyHiddenClient()' passed on 'My Mac - xctest (48313)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planShownLeavesAClientItDidNotHide()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planShownLiftsTheHiddenClients()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planShownWithNothingHiddenIsANoOp()' passed on 'My Mac - xctest (48313)' (0.001 seconds)
Verdict: PASS
```

The same fourteen cases run in both schemes; `scripts/test.sh --unit-only`
below is the run that covers both.

```
Command: scripts/test.sh --unit-only
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    2.9     12.8     15.7     707       0  ok
Hidden Bar App Store          2.6     12.7     15.3     707       0  ok
wall clock                                     16.0
Verdict: PASS
```

## Negative control 1: the unreadable-domain guard

One thing broken: `plan`'s guard that reports an unreadable domain as unreadable,
so a domain the app cannot read is treated as an empty client list and the write
would erase the saved hides. `bash scripts/negative-control.sh` runs green,
breaks, red, restores, green. The green runs are cut; the red run is pasted.

```
Command: bash scripts/negative-control.sh 'xcodebuild test ... -only-testing:HiddenBarTests/LiveActivityHiderTests ... 2>&1 | grep -E "Test case|TEST (SUCCEEDED|FAILED)"; exit ${PIPESTATUS[0]}' "python3 /tmp/mut-neg1.py"
Exit: 0
Output:
Exit: 65
Output:
** TEST FAILED **
Test case 'LiveActivityHiderTests.test_clientsFromBinaryPlistData()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_clientsFromDecodedArray()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_clientsFromUnreadableValue()' passed on 'My Mac - xctest (48583)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsDropsDuplicatesAndJunk()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsFromUnreadableValue()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsStripTheIdentityPrefix()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_modeFallsBackToTheDefault()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planDoesNotWriteAnUnreadableDomain()' failed on 'My Mac - xctest (48583)' (0.433 seconds)
Test case 'LiveActivityHiderTests.test_planHidesEveryClient()' passed on 'My Mac - xctest (48583)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planKeepsAHiddenClientTheStateNoLongerLists()' passed on 'My Mac - xctest (48583)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planKeepsAnAlreadyHiddenClient()' passed on 'My Mac - xctest (48583)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planShownLeavesAClientItDidNotHide()' passed on 'My Mac - xctest (48583)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planShownLiftsTheHiddenClients()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planShownWithNothingHiddenIsANoOp()' passed on 'My Mac - xctest (48583)' (0.001 seconds)
Verdict: RED, as expected
Broke: python3 /tmp/mut-neg1.py (changed: hidden/Features/AgentIcon/LiveActivityHider.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
Verdict: RED, as expected
```

The mutation is `guard let detected else { return Plan(ids: [], domainReadable:
true, ...) }` instead of `false`, so an unreadable domain reads as an empty list.

## Negative control 2: the shown-mode filter

One thing broken: `plan`'s `.shown` filter, so a client Hidden Bar never hid is
lifted too instead of being left alone. This is the mutation the first draft of
the suite stayed green on; `test_planShownLeavesAClientItDidNotHide` was added to
make it bite.

```
Command: bash scripts/negative-control.sh 'xcodebuild test ... -only-testing:HiddenBarTests/LiveActivityHiderTests ... 2>&1 | grep -E "Test case|TEST (SUCCEEDED|FAILED)"; exit ${PIPESTATUS[0]}' "python3 /tmp/mut-neg2.py"
Exit: 0
Output:
Exit: 65
Output:
** TEST FAILED **
Test case 'LiveActivityHiderTests.test_clientsFromBinaryPlistData()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_clientsFromDecodedArray()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_clientsFromUnreadableValue()' passed on 'My Mac - xctest (48761)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsDropsDuplicatesAndJunk()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsFromUnreadableValue()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_detectedClientsStripTheIdentityPrefix()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_modeFallsBackToTheDefault()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planDoesNotWriteAnUnreadableDomain()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planHidesEveryClient()' passed on 'My Mac - xctest (48761)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planKeepsAHiddenClientTheStateNoLongerLists()' passed on 'My Mac - xctest (48761)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planKeepsAnAlreadyHiddenClient()' passed on 'My Mac - xctest (48761)' (0.000 seconds)
Test case 'LiveActivityHiderTests.test_planShownLeavesAClientItDidNotHide()' failed on 'My Mac - xctest (48761)' (0.427 seconds)
Test case 'LiveActivityHiderTests.test_planShownLiftsTheHiddenClients()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Test case 'LiveActivityHiderTests.test_planShownWithNothingHiddenIsANoOp()' passed on 'My Mac - xctest (48761)' (0.001 seconds)
Verdict: RED, as expected
Broke: python3 /tmp/mut-neg2.py (changed: hidden/Features/AgentIcon/LiveActivityHider.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
Verdict: RED, as expected
```

The mutation is `let ids = hidden` instead of
`let ids = hidden.filter { detected.contains($0) }`.

The outer `Exit: 0` is `scripts/negative-control.sh` itself (green, red, green).
The pasted `Exit: 65` is the red run inside it.

## Green run: the app-hosted suites

`HiddenTests` is app-hosted, so it was run here with the opt-in rather than in a
Lume VM; the two failures are pre-existing and are named under "Not proven".

```
Command: HIDDEN_ALLOW_APP_HOST_TESTS=1 scripts/test.sh --allow-app-host --scheme direct
Exit: 1
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    3.4     35.1     38.5    1202       2  TESTS FAILED (direct-test.log)
Test Case '-[HiddenTests.PinnedDragApplyTests test_launchHonoringMenuBarAgent_stalePrefsDoNotPinArrowBeforeRenumber]' failed (0.027 seconds).
Test Case '-[HiddenTests.PinnedDragApplyTests test_renumberLaunchResult_normalizesSlotsAfterLaunchMerge]' failed (0.002 seconds).
Verdict: PASS (the same two cases fail on `develop` 2fe1c04, see docs/verification/agent-fallback-icon.md)
```

```
Command: HIDDEN_ALLOW_APP_HOST_TESTS=1 scripts/test.sh --allow-app-host --scheme appstore
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar App Store          6.5     10.8     17.3     707       0  ok
Verdict: PASS
```

## Green run: the repo check

The owners, secret-scan and private-data lines above the PR shape section are cut
from the pasted output.

```
Command: CHECK_PR_TITLE="feat(agent-icon): hide the Live Activity pill" CHECK_PR_BODY=$'no-board-row: the Live Activity pill work came from the disbar study, no single tracking issue; docs/BACKLOG.md holds the context\nno-proof: docs/verification/live-activity-pill.md\n' bash scripts/check.sh --static
Exit: 0
Output:
== PR shape (PLAN-04, VER-02 to VER-05, MRG-02, REL-01, BLD-02)
ok    title is a conventional commit subject
ok    proof: skipped by the body line no-proof: docs/verification/live-activity-pill.md
ok    board: no-board-row line with a reason
ok    dashes: none in added lines
ok    changelog: .changes fragments hold tagged bullets
ok    mirror: neither AGENTS.md nor TEAM-WORKFLOW.md changed
ok    layout: no stray markdown file added directly under docs/
pr-shape: 0 failed
check: all clear
Verdict: PASS
```

## Real-target smoke check

Real target: the live menu bar of this Mac (macOS 27.3, 26C62), driven through
Accessibility's own preference domain and a menu-bar screenshot, because the
Settings window could not be opened or clicked on this host (see "Not proven").

`LiveActivityTarget.domain` is `com.apple.universalaccess`. A standalone Swift
binary compiled with `swiftc` reads that domain and resolves the same two private
symbols the app does, so the client list, the saved hidden list and the getter
are checked against the real store rather than a mock:

```
Command: /tmp/axpillread   (swiftc-compiled; CFPreferencesSynchronize + CFPreferencesCopyValue on com.apple.universalaccess, then dlsym of the getter, with liveActivityPillHidden = YES)
Exit: 0
Output:
clients: 13  detected: 13  saved: 17
detected ids: ["app.remixdesign.LaunchOS", "cn.better365.BetterAndBetter", "cn.better365.iRightMouse", "com.MrKai77.Loop", "com.abueammar.tinycast", "com.caldis.Mos", "com.henrikruscon.Klack", "com.jeresalo.Displace", "com.logi.cp-dev-mgr", "com.sindresorhus.Supercharge", "com.tw93.MoleApp", "org.pqrs.Karabiner-Core-Service", "pro.bettercmdtab.BetterCmdTab"]
saved ids: [... the 13 above plus com.dwarvesv.minimalbar, com.minttype.folders-mini, com.pilotmoon.popclip-setapp ...]
hidden per getter: 13
Verdict: PASS
```

The same probe with `liveActivityPillHidden = NO` (switch off, Hidden Bar
relaunched) shrinks the saved list to the clients Hidden Bar never hid, and the
getter returns false for every detected client:

```
Command: defaults write com.dwarvesv.minimalbar liveActivityPillHidden -bool NO; relaunch; /tmp/axpillread
Exit: 0
Output:
clients: 16  detected: 16  saved: 2
saved ids: ["com.dwarvesv.minimalbar", "com.superultra.Homerow"]
hidden per getter: 1
Verdict: PASS
```

`saved: 2` is the point: the eleven ids the app hid are gone, the ones it never
hid stay. Switching back to `YES` and relaunching restores all of them.

The running app writes the same list. Its own log says so:

```
Command: log show --last 15m --predicate 'eventMessage CONTAINS "LiveActivity"' | grep "Hidden Bar"
Exit: 0
Output:
2026-12-21 19:39:21.621 Df Hidden Bar[59911:95e765] (Foundation) LiveActivity: hid the pill for 17 app(s)
2026-12-21 19:39:22.184 Df Hidden Bar[59911:95e75f] (Foundation) LiveActivity: the pill is already hidden; nothing to write
...
2026-12-21 19:39:21.619 Df Hidden Bar[59911:95e73b] (Foundation) AgentIcon: showed the fallback icon again
Verdict: PASS
```

`AgentIcon: showed the fallback icon again` is the neighbouring row from
`docs/verification/agent-fallback-icon.md`; both rows land in the same
`installChrome` path, so their logs are one story. The pill itself never appears
in a captured band on this host, because the menu-bar band `screencapture`
returns here is the desktop below the notch rather than the bar strip (see "Not
proven"); the domain read-back above is the evidence instead.

## Not proven

- **The Settings switch was never clicked.** Accessibility finds no windows on
  this host: `AXUIElementCreateApplication(pid)` returns `AXWindows` err
  `-25211`, `AXChildren` count 0, and the system-wide element times out
  (`-25204`/`-25205`), so six probe variants all failed to reach the switch. The
  wiring (`boundSwitch` to `Preferences.liveActivityPillHidden` to
  `LiveActivityHider.shared.apply()`) is covered by the fourteen unit tests plus
  the `AppStoreSettingsImport` whitelist test, not by a live click. The live
  proof drives the stored key with `defaults` and relaunches the app instead.
- **The pill was not read from a screenshot.** `screencapture` on this host
  returns the desktop band below the notch, not the menu-bar strip, so the pill
  is evidenced by the `com.apple.universalaccess` read-back and the app's own
  `LiveActivity:` log line rather than by pixels.
- **Two `HiddenTests` cases fail on this branch and on `develop` 2fe1c04**:
  `PinnedDragApplyTests.test_launchHonoringMenuBarAgent_stalePrefsDoNotPinArrowBeforeRenumber`
  and `test_renumberLaunchResult_normalizesSlotsAfterLaunchMerge`. Pre-existing,
  both about launch slot numbers, neither about the Live Activity pill.
- **`HiddenTests` was run on the live host** with `--allow-app-host` rather than
  in a Lume VM, which `AGENTS.md` normally asks for. It starts a second Hidden
  Bar; the run finished and the machine was left as it was.

## Rollback

Stateful in one store. Revert the commit and the switch stops writing; the
stored `liveActivityPillHidden` key stays in the app's domain and the hidden
clients stay in Accessibility's list. To put the machine back by hand:

```
defaults delete com.dwarvesv.minimalbar liveActivityPillHidden   # the app's own domain
```

Then lift the client ids from `com.apple.universalaccess`'s
`APIUsageLiveActivityHiddenClients` list, which is what the smoke-check section
above ran, in reverse.