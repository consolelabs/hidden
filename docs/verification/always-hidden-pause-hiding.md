# Verification: pause hiding releases the Always Hidden restriction (#637)

With "Pause hiding while macOS shows Now Playing, Focus and similar items" on, an app that runs from outside `/Applications` and sits right of the arrow stayed hidden whenever the Always Hidden section was on. macOS 27 hides such an app whenever Hidden Bar holds any restriction, and Hidden Bar held one on the expanded bar to keep the Always Hidden section out of view. The pause switch only gated the collapse.

## Root causes (on `develop` 7f44a68)

| # | Where | Defect |
|---|---|---|
| 1 | `hidden/Features/StatusBar/Engine/NativeVisibilityEngine.swift:454-465`, `applyExpandedPresentation()` | Holds the expanded restriction for the Always Hidden section without asking `pausesHidingForUnkeepableItems()` / `keepWholeBlocker`. Every expand hid the blocker. |
| 2 | same file, `:341-346`, `collapse()` | A collapse refused for a blocker returned early and left an already-held restriction in place (bar "expanded", app still hidden), and left the Always Hidden separator taken out of the bar. |
| 3 | same file, `:1276-1279`, `reconcileHold()` | Any launch, Pinned sections change or the end of presentation mode re-activated the expanded restriction without the blocker check. |
| 4 | `hidden/Common/Preferences.swift:281-289`, `StatusBarController.swift` | Flipping the switch posted `prefsChanged` and nothing acted on it for the engine: an already-held restriction stayed until the next collapse, and turning the switch off did not hold the section again. |

`StatusBarController.collapseMenuBar()` (`hideSeparators()` before `collapse()` under Pinned sections) is not a defect by itself: `hideSeparators()` calls `expand()`, which starts a restriction. With fix 1 it no longer lands when a blocker is known, and when one is in flight the refusal's `revealAll()` bumps the engine generation, so the late answer invalidates itself (test below). `areSeparatorsHidden` stays true after a refused collapse; the bar is whole and the next expand re-decides.

## The fix

- One predicate, `pauseBlocker(in:)` (`NativeVisibilityEngine.swift:487`): not presenting, switch on, `keepWholeBlocker` non-nil. The strict presentation list still outranks it.
- It is asked in `collapse()` (`:345`, now with `revealAll()` on refusal), `applyExpandedPresentation()` (`:462`) and `reconcileHold()` (`:1312`, expanded bar only).
- `pauseHidingDidChange()` (`:497`) re-decides an expanded bar when the switch flips; it compares against the last value it saw, so the other preferences that post `prefsChanged` do nothing. `StatusBarController.swift:278` calls it.
- No timer and no loop: `revealAll()` clears the assertion, which every re-entry (`reconcileHold`, `menuBarRearranged`, launch reads) checks first.

Behavior, stated plainly: while the switch is on and a blocker exists, the bar is whole, and the Always Hidden section shows with it. That is what "pause hiding" means; the section hides again at the first collapse or expand after the blocker is gone or the switch is off. A blocker that quits while the bar sits expanded is noticed at the next expand or collapse (no timer polls for it). A collapsed bar is not re-opened when the switch is turned on; the next collapse decides.

## Unit tests

`HiddenBarTests/MenuBarEngineTests.swift`, class `PauseHidingAlwaysHiddenTests` (11 tests, no app host):

| Path | Test |
|---|---|
| a. expand, Always Hidden on, switch on, blocker | nothing held, section shown; controls: switch off holds, switch on without a blocker holds |
| b. paused collapse (also under Pinned sections) | held restriction is invalidated, section shown, no new request; a restriction still in flight when the refusal lands is invalidated as it lands; next collapse hides again once the blocker is gone |
| c. live toggle | on: released at once; off: held again; an unchanged value does nothing; collapsed bar untouched |
| d. app launch while paused | the expanded restriction is dropped, not swapped |

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath $DD CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/PauseHidingAlwaysHiddenTests -testLanguage en -testRegion US
Exit: 0
Output:
** TEST SUCCEEDED **
Executed 11 tests, with 0 failures
Verdict: PASS
```

Whole `HiddenBarTests` bundle, same flags per scheme (`Debug-Direct` for "Hidden Bar", `Debug` for "Hidden Bar App Store"):

```
Command: xcodebuild test ... -scheme "Hidden Bar" -only-testing:HiddenBarTests            (and -scheme "Hidden Bar App Store" -configuration Debug)
Exit: 0
Output:
Hidden Bar:            ** TEST SUCCEEDED **   613 test cases passed, 0 failed
Hidden Bar App Store:  ** TEST SUCCEEDED **   622 test cases passed, 0 failed
Verdict: PASS
```

`HiddenTests` is app-hosted and starts Hidden Bar, so it was not run on the build host; CI runs it.

## Negative control

Each fix has its own break, so the expand fix cannot mask a reverted collapse fix. `mut.py` (not committed) is a one-line text replacement of the named code. Each block is a `scripts/negctl.sh` run: green, break, red, restore, green.

### Break expand

```
Command: bash scripts/negctl.sh "$TEST" "python3 mut.py expand"   # $TEST = the xcodebuild test line above, mutation: applyExpandedPresentation: the blocker check is switched off (`if false, let blocker = ...`)
Exit: 1
Output:
** TEST FAILED **
Test case 'PauseHidingAlwaysHiddenTests.testAnAppLaunchDoesNotRenewTheRestrictionWhilePausedForABlocker()' passed on 'My Mac - xctest' (0.340 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testAnUnrelatedPreferenceChangeLeavesTheRestrictionAlone()' passed on 'My Mac - xctest' (0.008 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testCollapseHidesAgainOnceTheBlockerIsGone()' passed on 'My Mac - xctest' (0.006 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarHoldsNothingWhilePausedForABlocker()' failed on 'My Mac - xctest' (0.109 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithoutABlocker()' passed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithPauseOff()' passed on 'My Mac - xctest' (0.004 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseReleasesTheHeldAlwaysHiddenRestriction()' passed on 'My Mac - xctest' (0.007 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseUnderPinnedSectionsDropsARestrictionStillInFlight()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOffHoldsAlwaysHiddenAgain()' failed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnLeavesACollapsedBarAlone()' passed on 'My Mac - xctest' (0.004 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnReleasesTheHeldRestrictionAtOnce()' failed on 'My Mac - xctest' (0.008 seconds)
Verdict: RED, as expected
```

### Break collapse

```
Command: bash scripts/negctl.sh "$TEST" "python3 mut.py collapse"   # $TEST = the xcodebuild test line above, mutation: collapse(): the `revealAll()` that follows a refusal is deleted
Exit: 1
Output:
** TEST FAILED **
Test case 'PauseHidingAlwaysHiddenTests.testAnAppLaunchDoesNotRenewTheRestrictionWhilePausedForABlocker()' passed on 'My Mac - xctest' (0.313 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testAnUnrelatedPreferenceChangeLeavesTheRestrictionAlone()' passed on 'My Mac - xctest' (0.006 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testCollapseHidesAgainOnceTheBlockerIsGone()' failed on 'My Mac - xctest' (0.000 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarHoldsNothingWhilePausedForABlocker()' passed on 'My Mac - xctest' (0.314 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithoutABlocker()' passed on 'My Mac - xctest' (0.007 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithPauseOff()' passed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseReleasesTheHeldAlwaysHiddenRestriction()' failed on 'My Mac - xctest' (0.042 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseUnderPinnedSectionsDropsARestrictionStillInFlight()' failed on 'My Mac - xctest' (0.004 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOffHoldsAlwaysHiddenAgain()' passed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnLeavesACollapsedBarAlone()' passed on 'My Mac - xctest' (0.012 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnReleasesTheHeldRestrictionAtOnce()' passed on 'My Mac - xctest' (0.005 seconds)
Verdict: RED, as expected
```

### Break reconcile

```
Command: bash scripts/negctl.sh "$TEST" "python3 mut.py reconcile"   # $TEST = the xcodebuild test line above, mutation: reconcileHold(): the expanded-bar blocker check is switched off (`if false, state == .expanded, ...`)
Exit: 1
Output:
** TEST FAILED **
Test case 'PauseHidingAlwaysHiddenTests.testAnAppLaunchDoesNotRenewTheRestrictionWhilePausedForABlocker()' failed on 'My Mac - xctest' (0.389 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testAnUnrelatedPreferenceChangeLeavesTheRestrictionAlone()' passed on 'My Mac - xctest' (0.008 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testCollapseHidesAgainOnceTheBlockerIsGone()' passed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarHoldsNothingWhilePausedForABlocker()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithoutABlocker()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithPauseOff()' passed on 'My Mac - xctest' (0.006 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseReleasesTheHeldAlwaysHiddenRestriction()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseUnderPinnedSectionsDropsARestrictionStillInFlight()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOffHoldsAlwaysHiddenAgain()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnLeavesACollapsedBarAlone()' passed on 'My Mac - xctest' (0.006 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnReleasesTheHeldRestrictionAtOnce()' passed on 'My Mac - xctest' (0.003 seconds)
Verdict: RED, as expected
```

### Break hook

```
Command: bash scripts/negctl.sh "$TEST" "python3 mut.py hook"   # $TEST = the xcodebuild test line above, mutation: pauseHidingDidChange(): the `applyExpandedPresentation()` call is deleted
Exit: 1
Output:
** TEST FAILED **
Test case 'PauseHidingAlwaysHiddenTests.testAnAppLaunchDoesNotRenewTheRestrictionWhilePausedForABlocker()' passed on 'My Mac - xctest' (0.365 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testAnUnrelatedPreferenceChangeLeavesTheRestrictionAlone()' passed on 'My Mac - xctest' (0.006 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testCollapseHidesAgainOnceTheBlockerIsGone()' passed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarHoldsNothingWhilePausedForABlocker()' passed on 'My Mac - xctest' (0.003 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithoutABlocker()' passed on 'My Mac - xctest' (0.008 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testExpandedBarStillHoldsAlwaysHiddenWithPauseOff()' passed on 'My Mac - xctest' (0.004 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseReleasesTheHeldAlwaysHiddenRestriction()' passed on 'My Mac - xctest' (0.004 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testPausedCollapseUnderPinnedSectionsDropsARestrictionStillInFlight()' passed on 'My Mac - xctest' (0.005 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOffHoldsAlwaysHiddenAgain()' failed on 'My Mac - xctest' (0.000 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnLeavesACollapsedBarAlone()' passed on 'My Mac - xctest' (0.312 seconds)
Test case 'PauseHidingAlwaysHiddenTests.testTurningPauseOnReleasesTheHeldRestrictionAtOnce()' failed on 'My Mac - xctest' (0.036 seconds)
Verdict: RED, as expected
```

Test names that contain "Pause", "Hold" or "Blocker" are shown as the runner printed them.

## macOS 27.2.1 guest

Guest `hb-macos2721`, macOS 27.2.1 (26B131), 1920x1200 (960x600 pt, bar 30 pt). Guest audio muted at boot (`osascript ... output muted true`, read back `true`). Hidden Bar builds: Developer ID signed (team W777S7V8TN), built from trusted refs by the gate kit's `hb-vm-build`, never run on the build host.

| Build | Ref | Version | CDHash |
|---|---|---|---|
| Control | `develop` 7f44a68 | 1.13.4 (25) | `b64a4a3a56de6554d535c785196ef6d88ff886c5` |
| Fix | this branch, 76a7538 (same engine code as 7ec9ef4) | 1.13.4 (25) | `b0b462329c36283b1fe7e56f107839e364f7fc2f` |
| Original in the guest, put back at the end | released 1.13.4 | 1.13.4 | `29dd50b102006c61c3f43f4c2e53c4ac07abac72` |

The app that macOS hides: **iStat Menus Menubar**, run from `~/Library/Application Support/iStat Menus 7/` (outside `/Applications`), pinned to Visible in Settings > Icons (`pinnedSections` = 0), Always Hidden section on, Pinned sections on (default), "Hide icons again" off. This is the situation of the issue: Settings > Advanced lists it under the pause switch ("Seen on this Mac: iStat Menus Menubar", `*-2b-*.png`). Synology Drive Client is installed in the guest but not signed in, so its menu bar part does not run; iStat is the same class (an allowed app that runs outside Applications). The arrow sits at x=646 pt; iStat items sit on both sides of it. The Always Hidden section is hidden and shown with the arrow's right-click set to "Show always-hidden icons" (the same call as Option-click, `showHideSeparatorsAndAlwayHideArea`); for Settings the right-click was set back to "Show menu". All clicks went in over VNC; the pause switch in the second scenario is the real switch in Settings > Advanced (VNC click), not `defaults write`.

All screenshots are in `always-hidden-pause-hiding/`: menu bar strips of the right 1140 px of the 1920 px frame, or the whole frame where the Settings window matters.

### 1. Pause switch on from the start; show, then hide the Always Hidden section

Preset (app quit): pause = on, right-click = show always-hidden. Launch, then two right-clicks on the arrow. Hidden Bar's log goes to `/tmp/hb.log` (`open --stderr`).

| Step | Control (7f44a68) | Fix (76a7538) |
|---|---|---|
| Launch | Collapse refused, bar whole, iStat visible: `hiding unavailable: ... they sit right of the arrow: ["iStat Menus Menubar"]` (`red-1a-launch-whole-bar.png`) | same |
| Right-click 1 (show the section), right-click 2 (hide it again) | **every iStat item is gone, left and right of the arrow** (`red-1b-after-hide-always-hidden.png`). The log shows a fresh read (`arrow at x=646.0; visible [..., "com.bjango.istatmenus.status"]`) and no refusal: the expanded bar took a restriction | **iStat stays visible**, the Always Hidden separator `\|` stays in the bar (`green-1-after-hide-always-hidden.png`). Same two reads in the log, `areSeparatorsHidden` = 1 afterwards |

Control verdict: RED, as expected (the bug). Fix verdict: PASS.

### 2. Switch off, restriction held; turn the switch on, off, on in Settings > Advanced

Preset: pause = off. Launch (collapses as before), click the arrow to expand: the restriction for the Always Hidden section is held and macOS hides iStat (`red-2a-held-pause-off.png`, `green-2a-held-pause-off.png`, both show the bar without iStat, which is the switch-off behavior). Open Settings > Advanced and click the pause switch.

| Step | Control (7f44a68) | Fix (76a7538) |
|---|---|---|
| Switch on | **iStat stays gone**, nothing in the log (`red-2b-switch-on-iStat-still-gone.png`: switch on, Advanced lists iStat, bar has no iStat) | **iStat is back at once**, the Always Hidden separator shows, log `hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole` (`green-2b-switch-on-iStat-back.png`) |
| Switch off | not run | the restriction is held again: iStat gone, section hidden (`green-2c-switch-off-held-again.png`) |
| Switch on again | not run | whole again (`green-2d-switch-on-whole-again.png`) |

Control verdict: RED, as expected. Fix verdict: PASS. After the three flips the process was alive (RSS about 120 MB) and the log held five lines for the whole scenario: no loop.

### 3. Arrow clicks with the switch on (fix only)

Three left-clicks on the arrow with the switch on: the bar stays whole every time and iStat stays visible (`green-3-after-arrow-clicks.png`); the log shows two section reads for the three clicks and no restriction.

### Guest cleanup

The original 1.13.4 was put back into `/Applications` (CDHash above, read back), the two test builds are kept under the guest's `~/hb-swap/`, the Hidden Bar preferences were put back (pause off, iStat pinned Always hidden, auto-hide on, right-click key removed), and `lume stop hb-macos2721` ran: `lume ls` shows every VM `stopped`.

## Not proven

- A blocker that starts while a restriction is held (a launch read merges sections only) is seen at the next expand or collapse, not at once.
- A Focus or Now Playing item that appears while the bar is expanded and whole is not seen until the next collapse measures it.
- `HiddenTests` (app-hosted) was left to CI, see above.

## Rollback

Revert the commit: the switch goes back to gating only the collapse. No stored setting changes.
