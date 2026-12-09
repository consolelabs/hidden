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

VM_SECTION_TODO

## Not proven

- A blocker that starts while a restriction is held (a launch read merges sections only) is seen at the next expand or collapse, not at once.
- A Focus or Now Playing item that appears while the bar is expanded and whole is not seen until the next collapse measures it.
- `HiddenTests` (app-hosted) was left to CI, see above.

## Rollback

Revert the commit: the switch goes back to gating only the collapse. No stored setting changes.
