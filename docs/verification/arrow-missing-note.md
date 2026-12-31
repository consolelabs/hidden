# Verification: Settings says when macOS gives the arrow no place

When macOS gives the arrow no place in the menu bar for five looks, one a second, the status card in Settings > General says so. The arrow counts as placed by the rule the native engine already uses, `NativeVisibilityEngine.isPlaced`. Nothing is counted while the menu bar is off screen, while Hidden Bar changes the bar, or in presentation mode.

## Green run

CI run 52953264227, on commit 97827db (later commits change documents only):

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   99.1     87.5    186.6    1085       0  ok
Hidden Bar App Store         62.2     34.6     96.8     712       0  ok
Verdict: PASS

## Negative control

Generated with `bash scripts/negative-control.sh`, the "negative control". The break judges the arrow also while the menu bar is off screen. `unit.sh` runs `ArrowPlacementWatchTests` and `SettingsModelTests` of `HiddenBarTests`.

```text
Command: bash <scratch>/unit.sh
Exit: 65
Output:
  ** TEST FAILED **
  Test case 'ArrowPlacementWatchTests.test_read_judgesOnlyABarOnScreenThatStandsStill()' failed on 'My Mac - xctest (22598)' (0.763 seconds)
Verdict: RED

Broke: sed -i.bak 's/return menuBarIsShown && !isMovingItems ? .missing : .unknown/return .missing/' hidden/Features/StatusBar/Engine/MenuBarEngine.swift (changed: hidden/Features/StatusBar/Engine/MenuBarEngine.swift)
```

Without the break:

```text
Command: bash <scratch>/unit.sh
Exit: 0
Output:
  ** TEST SUCCEEDED **
Verdict: PASS
```

## Tests that were red before their repair

CI runs 52951747788 and 52952474580, direct build:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
test_read_anArrowInTheOverflowButtonIsNotMissing: ("missing") is not equal to ("placed")
test_reopen_showsSettingsOnlyWhileTheArrowNoteIsUp: ("false") is not equal to ("true") - arrowMissing
test_arrowNote_growsThePaneInsideItsScrollView: ("0.0") is not equal to ("82.0") +/- ("1.0") - the note must not scroll the pane
Verdict: RED, as expected

- An arrow in the « button of macOS is parked at (0, -30). With a second display below the main one, that point is on that display, and the note would have come.
- General is taller than the window makes itself (720 pt), also in the build with the fewest rows, so it scrolls and the window keeps its height when the card grows. A new fit of the window was not needed and threw a scrolled pane back to its top, so it is gone.

## Live check (macOS 27.2.1 in a VM, Debug build of this branch)

The other app is a small test app that takes the same macOS restriction and lists nobody. The times come from the log line of the watch, the card from Accessibility.

| Row | Tries | Seen |
|---|---|---|
| Switch in System Settings > Menu Bar off at the start | 3 of 3 | note due after 5.3 to 5.4 s, card shows it |
| Same, then switch on and "Open Hidden Bar Again" | 3 of 3 | arrow back within 1.0 s, note gone |
| Another app holds the hiding at the start | 3 of 3 | note due after 5.1 to 5.3 s; when that app lets go the arrow is back and the note gone, without a new start |
| Normal start, 9 s | 3 of 3 | no note |
| Menu bar set to hide by itself, off screen in every look for about 11 s, then shown again for 7 s | 3 of 3 | no note |
| Start while another app is full screen, about 11 s | 1 of 1 | no note |
| Another app takes the hiding while Hidden Bar runs | 1 of 1 | arrow stays, no note |
| Note comes and goes in the open Settings window | 1 of 1 | the card changes, the window keeps its size |
| "Show this window when Hidden Bar opens" off, Hidden Bar opened again while the note is due | 1 of 1 | Settings opens with the note |
| Same, with the arrow in its place | 1 of 1 | no window, as before |
| ⌘Q in Settings while the arrow is missing | 1 of 1 | Hidden Bar quits |

Light:

![Light, the note in General](arrow-missing-note/light.png)

Dark:

![Dark, the note in General](arrow-missing-note/dark.png)

German:

![German, the note in General](arrow-missing-note/german.png)

## Not proven

- macOS 26, and the App Store build: tests only, never seen live.
- A second display, a notch, and a real product that hides icons.
- Hidden Bar had no Accessibility permission in the VM, so icons were not hidden during the runs, and presentation mode was not run live.
- The first three tries with a menu bar set to hide by itself were thrown away: a permission dialog was up and the bar stayed on screen.
- Languages other than English and German were not seen on screen, and no native speaker read the texts.
- A full menu bar, live. An arrow in « is told by its parked place, which only macOS 27 uses. If macOS leaves an arrow at the left edge because a notch leaves no room, for example on macOS 26, the code can not tell this from the switch, and the note would come with the wrong advice.
- The last commit, which takes the new fit of the window out, was not run in the VM.
