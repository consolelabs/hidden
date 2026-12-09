# Verification: clock clicks bar-wide, pinned extras left of the arrow

Two macOS 27 behavior fixes in the direct build, each reproduced on a build of `develop` (`3b1d87e`, Developer ID signed, CDHash `0ca60066c7ae816651a4f41cae1ebbb8107b940a`) in the Lume test guests before the change.

- Clock (#604, #616): a click on the clock in the top or bottom 4 pt of the menu bar was dropped while icons were hidden.
- Live Activities (#610): with Pinned sections on, the macOS extras row set to Visible and the pause switch on, a Live Activity left of the arrow stayed hidden.

The other two clusters (#603, #612) found no reproducible bug on `develop`; the write-up is in the PR body.

## Before the change: reproduced on `develop`

### #604 / #616 on macOS 27.2.1 (26B131), guest `hb-macos2721`

The clock's Accessibility frame is 22 pt tall inside a 30 pt bar; its hosting group is the full bar:

```
Command: osascript ax.scpt MenuBarAgent   (kit helper, run inside Terminal in the guest)
Exit: 0
Output:
AXGroup | desc=group | x=816 y=0 w=123 h=30
  AXMenuBarItem | id=com.apple.menuextra.clock | desc=status menu | x=816 y=4 w=123 h=22
Verdict: PASS
```

Control, Hidden Bar quit: macOS opens Notification Center for a click at every height of the bar.

```
Command: hb-vnc mclick 1750,<y> at the clock (1 pt = 2 px), Hidden Bar not running, then read the panel
Exit: 0
Output:
y=1px (0.5pt): panel open
y=3px (1.5pt): panel open
y=53px (26.5pt): panel open
y=55px (27.5pt): panel open
y=57px (28.5pt): panel open
y=59px (29.5pt): panel open
Verdict: PASS
```

The `develop` build, bar collapsed, same clicks. Only the click at the middle of the bar opens the panel; the four others are dropped:

```
Command: hb-vnc mclick 1750,<y>; /tmp/hb.log read after each click
Exit: 0
Output:
y=30px (15.0pt): OPEN    NativeVisibility: a click on the clock while collapsed; expanding
y=3px (1.5pt): CLOSED    NativeVisibility: clock click dropped: the click was beside the clock, not on it
y=5px (2.5pt): CLOSED    NativeVisibility: clock click dropped: the click was beside the clock, not on it
y=57px (28.5pt): CLOSED  NativeVisibility: clock click dropped: the click was beside the clock, not on it
y=59px (29.5pt): CLOSED  NativeVisibility: clock click dropped: the click was beside the clock, not on it
Verdict: RED, as expected (the bug)
```

Checked and not a bug: with "Automatically hide and show the menu bar" on, clicks at 15 pt and 24 pt on the clock both opened the panel.

### #610 on macOS 27.3 (26C5035r), guest `hb-macos273`

A Clock app timer (15 min) puts a Live Activity pill in the bar. Expanded, it sits left of the arrow (pill at x 622 to 694 pt, arrow at 718 pt): `610-pill-left-of-arrow-expanded.png`. With the pause switch on (`pauseHidingForUnkeepableItems = 1`) and the macOS extras row set to Visible (`pinnedSections` `com.apple.controlcenter` = 0), Hidden Bar collapses and the pill is gone: `610-before-extras-visible-still-hidden.png`.

```
Command: defaults write com.dwarvesv.minimalbar pinnedSections -dict-add com.apple.controlcenter -int 0; relaunch Hidden Bar; read /tmp/hb.log
Exit: 0
Output:
NativeVisibility: arrow at x=718.0; visible ["com.apple.UIKitSystemApp", "com.apple.campo", "com.apple.chronod", "com.apple.controlcenter", "com.apple.sharingd"], hidden [], always hidden []
Verdict: RED, as expected (the bug: no "hiding unavailable" line, the bar collapsed, the pill stayed hidden)
```

## Unit tests

Pure `HiddenBarTests` (no app host, nothing launched), both schemes, after the change:

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -only-testing:HiddenBarTests
Exit: 0
Output:
599 test cases passed, 0 failed
** TEST SUCCEEDED **
Verdict: PASS
```

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -only-testing:HiddenBarTests
Exit: 0
Output:
607 test cases passed, 0 failed
** TEST SUCCEEDED **
Verdict: PASS
```

The new tests, run alone:

```
Command: xcodebuild test ... -only-testing:HiddenBarTests/NativeVisibilityEngineTests
Exit: 0
Output:
Test case 'NativeVisibilityEngineTests.testAClickAtTheTopEdgeOfTheBarIsAClockClick()' passed (0.513 seconds)
Test case 'NativeVisibilityEngineTests.testClockClickFrameKeepsTheItemsHorizontalExtentAndFallsBackToTheItem()' passed (0.005 seconds)
Test case 'NativeVisibilityEngineTests.testClockClickFrameTakesTheWholeBarHeightFromTheHostingGroup()' passed (0.004 seconds)
** TEST SUCCEEDED **
Verdict: PASS
```

```
Command: xcodebuild test ... -only-testing:HiddenBarTests/PinnedSystemExtrasTests
Exit: 0
Output:
** TEST SUCCEEDED **
Test case 'PinnedSystemExtrasTests.testCountingExtrasAsVisibleAddsTheOnesLeftOfTheArrowOnce()' passed (0.001 seconds)
Test case 'PinnedSystemExtrasTests.testEverySystemExtraIsListedWhereverItSitsAndOnlyTheOnesRightOfTheArrowAreVisible()' passed (0.000 seconds)
Test case 'PinnedSystemExtrasTests.testExtrasPinnedHiddenStillCollapseWhenOneSitsLeftOfTheArrow()' passed (0.391 seconds)
Test case 'PinnedSystemExtrasTests.testPinnedVisibleExtrasDoNothingWithoutThePauseSwitch()' passed (0.007 seconds)
Test case 'PinnedSystemExtrasTests.testPinnedVisibleExtrasKeepTheBarWholeWhenMacOSHidesOneLeftOfTheArrow()' passed (0.007 seconds)
Test case 'PinnedSystemExtrasTests.testWithoutPinnedSectionsThePositionStillDecides()' passed (0.008 seconds)
Verdict: PASS
```

## Negative control

Clock: `SystemMenuBarClock.clickFrame` was changed to return the item's own frame (the pre-fix behavior), then `NativeVisibilityEngineTests` ran:

```
Command: xcodebuild test ... -only-testing:HiddenBarTests/NativeVisibilityEngineTests   (clickFrame returns item)
Exit: 65
Output:
Test case 'NativeVisibilityEngineTests.testAClickAtTheTopEdgeOfTheBarIsAClockClick()' failed (0.534 seconds)
Test case 'NativeVisibilityEngineTests.testClockClickFrameTakesTheWholeBarHeightFromTheHostingGroup()' failed (0.013 seconds)
** TEST FAILED **
Verdict: RED, as expected
```

Live Activities: the call `layout.countSystemExtrasAsVisible()` was removed from `NativeVisibilityEngine.withLayout`, then `PinnedSystemExtrasTests` ran:

```
Command: xcodebuild test ... -only-testing:HiddenBarTests/PinnedSystemExtrasTests   (the call removed)
Exit: 65
Output:
** TEST FAILED **
Test case 'PinnedSystemExtrasTests.testPinnedVisibleExtrasKeepTheBarWholeWhenMacOSHidesOneLeftOfTheArrow()' failed (0.108 seconds)
Verdict: RED, as expected
```

Both files were restored from a copy taken before the change; the full suites above ran on the restored files.

## Repo gates

```
Command: bash scripts/check-owners.sh && bash scripts/secret-scan.sh && bash scripts/check-no-tenant-leak.sh
Exit: 0
Output:
owners: 49 paths, all have a row
secret-scan: 534 tracked files, no secret found
check-no-tenant-leak: PASS (526 tracked files, 0 leaks)
Verdict: PASS
```

## Not proven

- The fixed build in the Lume guests: this file is committed first so the branch can be pushed and built; the run on the fixed build follows in a later commit.
- `HiddenTests` (they launch the app as test host) were not run: the test guests have no Xcode, and the rule is no app tests on the Mini's desktop.
- Command-drag of a Live Activity (the second half of #610): Command-drag does not register over VNC on 27.3, so neither outcome is claimed.
