# Verification: Settings says when macOS gives the arrow no place

When macOS gives the arrow no place in the menu bar for five looks, one a second, the status card in Settings > General says so. The arrow counts as placed by the rule the native engine already uses, `NativeVisibilityEngine.isPlaced`. Nothing is counted while the menu bar is off screen, while Hidden Bar changes the bar, or in presentation mode.

## Green run

CI run 52948408105, on commit cc07786 (later commits add documents and pictures only):

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   69.6     79.0    148.6    1082       0  ok
Hidden Bar App Store         77.1     33.6    110.7     711       0  ok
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
- With "show Settings at launch" off, opening the app again showed no Settings window (1 of 1). Such a user does not see the note. This change leaves that as it is.
