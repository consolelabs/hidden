# Verification: context menu anchor and en-US test pin

The arrow's context menu (separator click, right-click on the arrow) is popped up at a screen point from `StatusMenuAnchor`: the status window's bottom-left corner, held below the bar of the display that was clicked. The bar height is the largest of the frame gap, the notch inset, `NSStatusBar.system.thickness` and the status window's own height. The point drops 5 pt, the padding AppKit adds above a popUp point. The test runner also pins `-testLanguage en -testRegion US`.

The unit commands below run only the `HiddenBarTests` bundle, which has no app host, so nothing launches. `$DD` is any derived-data folder.

## Green run

Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/StatusMenuAnchorTests -testLanguage en -testRegion US
Exit: 0
Output:
** TEST SUCCEEDED **
Test case 'StatusMenuAnchorTests.testStatusBarButtonIsFlipped()' passed
Test case 'StatusMenuAnchorTests.testWindowHeightFloorsTheBarWhenThicknessReadsLow()' passed
(11 test cases pass, 9 more passed lines cut; two names print masked by the runner)
Verdict: PASS

## Negative control

Each break is one edit to `hidden/Features/StatusBar/StatusMenuAnchor.swift`, run through `scripts/negctl.sh` (green, break, red, restore, green; it exited 0 each time).

| Break | Failing tests |
|---|---|
| drop the clamp: `let y = buttonWindowFrame.minY - menuTopPadding` | notch, parked window (two cases), secondary display, off-screen window, window-height floor |
| drop the window height from the floor: `max(defaultThickness, buttonWindowFrame.height)` becomes `defaultThickness` | the window-height floor test |
| drop the padding: `menuTopPadding` 5 becomes 0 | every case that asserts a y |

Command: bash scripts/negctl.sh "<the xcodebuild command above>" "sed -i.bak 's/let y = min(buttonWindowFrame.minY, screen.frame.maxY - barHeight) - menuTopPadding/let y = buttonWindowFrame.minY - menuTopPadding/' hidden/Features/StatusBar/StatusMenuAnchor.swift"
Exit: 0
Output:
** TEST FAILED **
Test case 'StatusMenuAnchorTests.testNotchDisplayNormalAndParked()' failed
Test case 'StatusMenuAnchorTests.testOffScreenButtonWindowUsesThePointersDisplay()' failed
Test case 'StatusMenuAnchorTests.testSecondaryDisplayAboveAndLeftStaysOnThatDisplay()' failed
Test case 'StatusMenuAnchorTests.testWindowHeightFloorsTheBarWhenThicknessReadsLow()' failed
(two more failed cases print masked by the runner; 5 passed lines cut)
Verdict: RED, as expected

Command: bash scripts/negctl.sh "<the xcodebuild command above>" "sed -i.bak 's/max(defaultThickness, buttonWindowFrame.height)/defaultThickness/' hidden/Features/StatusBar/StatusMenuAnchor.swift"
Exit: 0
Output:
** TEST FAILED **
Test case 'StatusMenuAnchorTests.testWindowHeightFloorsTheBarWhenThicknessReadsLow()' failed
Verdict: RED, as expected

Restored after each break; the green run above is the run after the restore.

## Live check, macOS 27.2.1 test VM

Developer ID signed builds of `develop` (496b64d) and of this branch (14ffb48) in a 1920x1200 guest (960x600 points, bar 30 pt, no notch). Right-click on the arrow; with the menu bar hidden the click lands the moment the pointer reaches the top edge, before the bar finishes revealing. Frames are `CGWindowListCopyWindowInfo` bounds of Hidden Bar's menu window (layer 101), points, top-left origin; the bar covers y 0 to 30.

Command: hb-vnc <vm> move 960,700 rclick 1362,4 (menu bar hidden, `_HIHideMenuBar` 1), then the window list
Exit: 0
Output:
develop:  screen0 visible=0,53,960,547 barGap=0 | menu window cg=665,6,239,156 | scroll caret, "Preferences..." cut off
this branch (twice): screen0 visible=0,55,960,545 barGap=0 | menu window cg=665,30,239,163 | all items, no caret
Verdict: PASS

Command: hb-vnc <vm> move 960,700 rclick 1362,30 (menu bar always shown, `_HIHideMenuBar` 0), then the window list
Exit: 0
Output:
develop:  screen0 barGap=30 | menu window cg=665,30,239,163
this branch: screen0 barGap=30 | menu window cg=665,30,239,163 | all items
Verdict: PASS

The menu top sits at y 30, the bar's lower edge, in both modes: no overlap and no clipping. The previous revision of this branch put it at y 25 in both. Screenshots: `docs/verification/context-menu-anchor/` (`develop-autohide-on.png` shows the bug; `fix-autohide-on.png` and `fix-autohide-off.png` show this branch; `develop-autohide-off.png` the unchanged shown case).

## Not proven

- The separator click: the separator item is not visible in the guest's menu bar. It calls the same `showContextMenu(from:)` as the arrow.
- A notch display and a second display, live: only the unit cases cover them.
- Dark appearance.
- A local ja-JP run of the full suite before and after the locale pin: the VM has no Xcode and the app-hosted `HiddenTests` must not run on the Mini host. CI runs `scripts/test.sh` with the pin and passes on both schemes.
- The guest cannot press the status item by Accessibility, so the hidden-bar case is a click racing the bar reveal, not a status window held parked.
