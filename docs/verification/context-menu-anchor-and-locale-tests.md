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
