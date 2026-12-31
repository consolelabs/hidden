# Verification: a full-screen click is not a clock click (#677)

A click counts as a clock click only when the window that took it is at the menu bar's level or above. In full screen with the bar hidden the app's own window (layer 0) takes the click, so Hidden Bar no longer replays it. The earlier version of this change read `visibleFrame`, which keeps its 30 pt gap in full screen on macOS 27.2.1 and so did not stop the replay.

The check covers clicks inside the menu bar strip only. A click just below the strip always lands on an app's window, so guarding the "just outside the menu bar strip" note the same way would remove that note everywhere.

## Unit tests, both schemes

Command: bash scripts/test.sh --unit-only
Exit: 0
Output:
```text
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   21.7     25.4     47.1     668       0  ok
Hidden Bar App Store         21.5     27.2     48.7     676       0  ok
```
Verdict: PASS

## Negative control

Mutation: removed `guard !landedOnAppWindow() else { return (nil, nil) }` from `ClockMouseDown.evaluate`.

Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -derivedDataPath "$TMPDIR/hbdd" -only-testing:HiddenBarTests/ClockClickReplayTests/testFullScreenClickOnAppWindowIsNotAClockClick
Exit: 65
Output:
```text
Test case 'ClockClickReplayTests.testFullScreenClickOnAppWindowIsNotAClockClick()' failed
** TEST FAILED **
```
Verdict: RED, as expected

Restored the file and ran all of `ClockClickReplayTests` again: exit 0.

## Not proven

- No live full-screen run by the author. The app may only be launched in a Lume VM, and none was available. The live table in the review of #696 was measured with the same window check in a scratch copy, not with this commit.
- Chrome itself, a notched display, and a second display in full screen.
