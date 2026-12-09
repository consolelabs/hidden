# Verification: clock clicks bar-wide, pinned extras left of the arrow

Three macOS 27 behavior fixes in the direct build, each reproduced on a build of `develop` (`3b1d87e`, Developer ID signed, CDHash `0ca60066c7ae816651a4f41cae1ebbb8107b940a`) in the Lume test guests before the change.

- Clock (#604, #616): a click on the clock in the top or bottom 4 pt of the menu bar was dropped while icons were hidden.
- Live Activities (#610): with Pinned sections on, the macOS extras row set to Visible and the pause switch on, a Live Activity left of the arrow stayed hidden.
- Late icons (#612): with an always-hidden app pinned, an app whose icon appears more than 10 s after it starts never reached Settings > Icons.

#603 found no reproducible bug on `develop`; the write-up is in the PR body.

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

Control, Hidden Bar quit: macOS opens Notification Center for a click at every height of the bar. (One earlier screenshot at 28.5 pt showed no panel; screenshots in this guest can lag the screen, and the cause was not pinned down. The sweep below reads the panel state after each click, and the fixed-build run further down opens the panel at 28.5 pt through Hidden Bar's replay, which would not work if macOS rejected a click at that height.)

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

### #612 on macOS 27.2.1 (26B131), guest `hb-macos2721`

The guest holds an always-hidden pinned app (iStat Menus Status, `pinnedSections` = 2), so every expand keeps a restriction held and no collapse reads the whole bar. A test app (`StatusProbe`, an `LSUIElement` agent in `/Applications`, ad hoc signed, built for this run) puts its status item up 25 s after it starts.

```
Command: echo 25 > ~/.statusprobe-delay; open -g -a /Applications/StatusProbe.app; wait 43 s; click the arrow (expand), park the pointer, wait for the auto-collapse (22 s); defaults read com.dwarvesv.minimalbar pinnedSections | grep -c probe
Exit: 0
Output:
NativeVisibility: holding 5 apps (was 4); newly allowed ["com.probe.statusprobe"]
NativeVisibility: no status item found for a launched app after 3 reads; the next collapse reads it
table-has-probe=0   (after the expand and the auto-collapse: no read happened, the app is not listed)
Verdict: RED, as expected (the bug: the icon is on screen, the app is not in the Icons list)
```

Control, same app on `hb-macos273` with no always-hidden app (every collapse reads the whole bar): the app is listed at the next collapse, so the gap needs the held restriction.

```
Command: defaults read com.dwarvesv.minimalbar pinnedSections | grep probe   (after the next auto-collapse)
Exit: 0
Output:
    "com.probe.statusprobe" = 0;
Verdict: PASS
```

## After the change: fixed builds in the guests

Developer ID signed builds of pushed commits: `79093ae` (CDHash `4def4123d1ba134cec85a9b0b75987af3ffdad3d`) for the clock and Live Activity checks, `7679b42` (CDHash `7c6a14defb0567985ffc18f2083b7e55b0501e3f`) for the late-icon check. The two differ only in the launch-read waits, the known limits page and this file.

```
Command: hb-vnc mclick 1750,<y> at the clock on hb-macos2721 (27.2.1), bar collapsed, fixed build; /tmp/hb.log read
Exit: 0
Output:
y=30px (15.0pt): OPEN
y=3px (1.5pt): OPEN
y=5px (2.5pt): OPEN
y=57px (28.5pt): OPEN
y=59px (29.5pt): OPEN
NativeVisibility: a click on the clock while collapsed; expanding   (5 times, one per click)
NativeVisibility: lifting the restriction for a click on the clock  (5 times)
no "clock click dropped" line
Verdict: PASS
```

```
Command: Clock timer running on hb-macos273 (27.3); pinned "macOS extras" = Visible; pause switch on; fixed build started; /tmp/hb.log read
Exit: 0
Output:
NativeVisibility: macOS hid ["live-activity-pill-com.apple.ClockAngel"] although they sit right of the arrow; keeping the bar whole while they are there
NativeVisibility: visible without a bundle id []; visible system extras to check ["live-activity-pill-com.apple.ClockAngel"]
NativeVisibility: hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole
Verdict: PASS (the pill stays on screen: 610-after-pill-stays-visible.png)
```

```
Command: echo 25 > ~/.statusprobe-delay; open -g -a /Applications/StatusProbe.app; wait 43 s; defaults read com.dwarvesv.minimalbar pinnedSections | grep -c probe   (hb-macos2721, always-hidden app pinned, build 7679b42)
Exit: 0
Output:
NativeVisibility: holding 5 apps (was 4); newly allowed ["com.probe.statusprobe"]
NativeVisibility: a launched app showed its status item while a restriction is held; it is visible
table-has-probe=1
Verdict: PASS
```

Checked on the way and not a bug: relaunching the probe (set visible) while collapsed kept it visible (#603 path), and a click at the middle of the clock with a notification banner on screen opened the panel on the first click.

## Unit tests

Pure `HiddenBarTests` (no app host, nothing launched), both schemes, after the change:

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -only-testing:HiddenBarTests
Exit: 0
Output:
600 test cases passed, 0 failed
** TEST SUCCEEDED **
Verdict: PASS
```

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -only-testing:HiddenBarTests
Exit: 0
Output:
609 test cases passed, 0 failed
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

Late icons: the waits in `NativeVisibilityEngine.launchReadWaits` were set back to `[1, 2, 7]`, then `LaunchedAppDiscoveryTests` ran:

```
Command: xcodebuild test ... -only-testing:HiddenBarTests/LaunchedAppDiscoveryTests   (waits back to [1, 2, 7])
Exit: 65
Output:
** TEST FAILED **
Test case 'LaunchedAppDiscoveryTests.testAnIconThatAppearsEightySecondsAfterTheStartIsStillListed()' failed (0.367 seconds)
Test case 'LaunchedAppDiscoveryTests.testTheReadsAreBounded()' failed (0.004 seconds)
Verdict: RED, as expected
```

```
Command: xcodebuild test ... -only-testing:HiddenBarTests/LaunchedAppDiscoveryTests   (restored)
Exit: 0
Output:
** TEST SUCCEEDED **
Test case 'LaunchedAppDiscoveryTests.testAnIconThatAppearsEightySecondsAfterTheStartIsStillListed()' passed (0.004 seconds)
Test case 'LaunchedAppDiscoveryTests.testTheReadsAreBounded()' passed (0.003 seconds)
Verdict: PASS
```

Each file was restored from a copy taken before the change; the full suites above ran on the restored files.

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

- The #633 hold-and-replay of a click that lands during a hide-list swap: the swap lasts about 100 ms and cannot be timed over VNC, so it is covered by the existing unit tests only.
- `HiddenTests` (they launch the app as test host) were not run: the test guests have no Xcode, and the rule is no app tests on the Mini's desktop.
- Command-drag of a Live Activity (the second half of #610): Command-drag does not register over VNC on 27.3, so neither outcome is claimed.
- The pinned "macOS extras" row can go back to Hidden when an extra comes or goes (the resolver reads the change of position as a drag). `testThePinnedExtrasRowFollowsAPositionChangeUnlessDragsAreIgnored` shows it, and that "Ignore drags" on the row prevents it. Exempting the row in code is a product call and is not part of this change.
- The text of the arrow notice still says the items "sit right of the arrow"; for a Live Activity left of it that is wrong. Changing it touches every locale and is not part of this change.
- #603: the arrow frame was not measured before and after the section read; one read on `hb-macos2721` (a quick expand and collapse with an always-hidden app pinned) logged an inventory but no "arrow at" line and no timeout line, which is not explained.
