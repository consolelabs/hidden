# Verification: the Settings window can be dragged taller

The user can drag the height of the Settings window. The height is stored in `settingsWindowHeight`, holds for every tab and after a restart, and is limited to the screen the window is on. Until the window is dragged it is as tall as before: its pane, up to 720 pt, or the screen when that is smaller. That is also the smallest it gets. The list on the Icons tab, 360 pt before, takes the new height up to its last row. The width stays fixed.

## Green run

CI of the pull request, run 52930836085, before the repair in "Between two screens":

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   59.5     68.7    128.2    1056       0  ok
Hidden Bar App Store         66.4     37.7    104.1     691       0  ok
Verdict: PASS

## Negative control

Generated with `bash scripts/negative-control.sh`, the "negative control". The break takes the dragged height out, which is how the window behaved before. `unit.sh` runs `xcodebuild test -only-testing:HiddenBarTests/SettingsModelTests`.

Command: bash <scratch>/unit.sh
Exit: 65
Output:
	SettingsModelTests.test_windowHeight_chosen()
** TEST FAILED **
Test case 'SettingsModelTests.test_windowHeight_chosen()' failed on 'My Mac - xctest (32054)' (0.445 seconds)
Test case 'SettingsModelTests.test_windowHeight_untouched()' passed on 'My Mac - xctest (32054)' (0.001 seconds)
Verdict: RED, as expected

Broke: sed -i '' 's/min(max(smallest(needed: needed, screen: screen), chosen), screen)/smallest(needed: needed, screen: screen)/' hidden/Features/Settings/SettingsModel.swift (changed: hidden/Features/Settings/SettingsModel.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).

## Between two screens

Between a large and a small screen, a new height with the top edge fixed can put most of the window back on the screen it came from, which asks for the other height again. The new test ran first with that logic:

Command: bash <scratch>/unit.sh
Exit: 65
Output:
SettingsModelTests.test_windowHeight_settlesBetweenTwoScreens()
** TEST FAILED **
Test case 'SettingsModelTests.test_windowHeight_chosen()' passed on 'My Mac - xctest (7268)' (0.000 seconds)
Test case 'SettingsModelTests.test_windowHeight_settlesBetweenTwoScreens()' failed on 'My Mac - xctest (7268)' (0.491 seconds)
Test case 'SettingsModelTests.test_windowHeight_untouched()' passed on 'My Mac - xctest (7268)' (0.000 seconds)
Verdict: RED, as expected

The window now waits for the end of a drag, and is then resized once to lie inside the screen most of it is on. The same command after the repair:

Command: bash <scratch>/unit.sh
Exit: 0
Output:
** TEST SUCCEEDED **
Test case 'SettingsModelTests.test_windowHeight_settlesBetweenTwoScreens()' passed on 'My Mac - xctest (22425)' (0.001 seconds)
Verdict: PASS

`test_height_changesOnceAfterADragToAnotherScreen` checks the same on the window itself, in CI.

## Live check (macOS 27.3 in a VM, Debug build of this branch, 40 apps in Icons)

Mouse drags over VNC; heights read from the window server. One run of each step.

| Step in the live app | Window height | Stored |
|---|---|---|
| Not dragged: General, Icons, About | 720, 582, 442 | nothing |
| General, bottom edge dragged down | 939 | 939 |
| About, Icons, closed and opened, app started again | 939 each | 939 |
| Screen changed to 1024x640 (610 usable), then back to 1920x1200 | 610, then 939 | 939 |
| Edge dragged up as far as it goes: General, About | 720, 442 | 720, 442 |
| Double click on the title bar, at 800 | 800 | 800 |
| Double click on the bottom edge, at 800 | 1077, down to the screen edge | 1077 |
| Stored 1300 on a screen with 1170 usable | 1170 | 1300 |

General, Icons and About after one drag, light:

![General, Icons and About after one drag](settings-window-height/live-dragged.png)

Drawn by the app itself (`-settingsSnapshotDir`) from fixed data. Each row: not dragged and 1000 pt, light, then the same in dark. Icons in German with 11 apps, where the list ends with its last row:

![Icons in German](settings-window-height/icons-german.png)

About, the shortest pane:

![About](settings-window-height/about.png)

## Not proven

- The window on a second display. A virtual display was added to the VM, but the window was not moved onto it, so dragging the window to a smaller display and losing the display it stands on were not seen. Tests cover the first with made-up screens. The live check ran before the repair of "Between two screens".
- The tests of the window itself (`SettingsWindowTests`) ran in CI only, and not against a broken build.
- App Store build and macOS 26: tests in CI only, no live window.
