# Verification: hover-to-expand reveals the bar quickly

With "Rest the pointer on the menu bar" on, resting the pointer on the menu bar could take well over a second to reveal the hidden icons, or not reveal them until the pointer moved again.

## Root causes (on `develop` 6e69958)

| # | Where | Defect |
|---|---|---|
| 1 | `hidden/Features/StatusBar/StatusBarController.swift`, `syncHoverToExpand()` | Only `NSEvent.addGlobalMonitorForEvents(.mouseMoved)` was installed. A global monitor gets no events for the app's own windows, so a pointer arriving on the arrow or a separator never started the dwell timer; the bar expanded only after the pointer moved onto another app's part of the bar. |
| 2 | same function | The dwell timer was created with `Timer.scheduledTimer`, which runs in the default run loop mode only, so it stalls while the run loop is in event tracking mode. |
| 3 | same function | The dwell was 0.5 s on top of the above. |

## The fix

- A local `.mouseMoved` monitor next to the global one; both call one handler, `handleHoverMouseMoved()`. Both are removed when the preference is turned off and in `deinit`.
- The dwell timer is added to `RunLoop.main` in `.common` modes.
- The dwell is read from `Preferences.hoverToExpandDelay`: 0.3 s by default, settable from 0 to 5 s with `defaults write com.dwarvesv.minimalbar hoverToExpandDelay -float <s>`, no Settings row. 0 expands on the first move into the bar, with no timer. A value out of range or of the wrong type reads as the default.
- Unit tests: `HoverToExpandDelayTests` in `HiddenBarTests/SettingsModelTests.swift` (unset, 0, in range, out of range and wrong type), in an existing file so the Xcode project file is untouched.
- With the default, a pointer passing through the bar still does not expand it: the timer is cancelled on the first move out of the band, and the band is checked again when the timer fires.

## Collapse when the pointer leaves

- New option, off by default, no Settings row: `collapseWhenPointerLeaves` (Bool) and `collapseWhenPointerLeavesDelay` (0 to 5 s, default 0).
- On a move out of the menu bar band with the bar expanded, the bar collapses through the same path as `hideOffMenuBar` (`userChangedBar()` then `collapseMenuBar()`), only if the pointer has been on the bar since the expand (`pointerVisitedBarSinceExpand`, set in `expandMenubar()`), so a keyboard expand with the pointer elsewhere is not closed by the next move.
- It waits while `isShowingOwnMenu` or `defersCollapseApartFromPointer` holds (Settings window, arrivals prompt, Notification Center, palette, a popup from an icon), retrying every 0.5 s rather than on every move, so the window list is not read per mouse event.
- The mouse monitors are installed when either hover to expand or this option is on.
- Unit tests: `CollapseWhenPointerLeavesPreferenceTests` in `HiddenBarTests/SettingsModelTests.swift`.

## Settings rows

- Settings › General, section "Also show hidden icons when you", under "Rest the pointer on the menu bar": a "Wait before showing" popup (`HoverDelayChoice.delays`: Instantly, 0.1, 0.2, 0.3, 0.5, 1 s; titles from `MeasurementFormatter`, so only "Instantly" is a new string), disabled while hover to expand is off, and a "Hide when the pointer leaves the menu bar" switch with the caption "Waits while a menu from an icon is open."
- A value set from the command line that is not in the list selects the nearest row and is not rewritten until the user picks one.
- Four new strings, in all 15 `Localizable.strings` tables (`LocaleCoverageTests`). The word for "icon" follows each table's existing term.
- Unit tests: `HoverDelayChoiceTests` in `HiddenBarTests/SettingsModelTests.swift`.
- Screenshots of the section (light, dark, German) are in the PR description.

## Checks

Static check that the parts of the change are in place and both files parse:

```
Command: f=hidden/Features/StatusBar/StatusBarController.swift; p=hidden/Common/Preferences.swift; if grep -q "addLocalMonitorForEvents(matching: .mouseMoved)" $f && grep -q "RunLoop.main.add(timer, forMode: .common)" $f && grep -q "let dwell = Preferences.hoverToExpandDelay" $f && grep -q "guard pointerVisitedBarSinceExpand, pointerLeftTimer == nil" $f && grep -q "if isShowingOwnMenu || defersCollapseApartFromPointer" $f && grep -q "static let defaultHoverToExpandDelay: TimeInterval = 0.3" $p && swiftc -parse $f && swiftc -parse $p; then echo "hover wiring present"; else echo "hover wiring missing"; exit 1; fi
Exit: 0
Output:
hover wiring present
Verdict: PASS
```

### Negative control

Run with `bash scripts/negctl.sh`. Broke one thing: dropped the popup and Settings hold from the pointer-left collapse.

```
Command: f=hidden/Features/StatusBar/StatusBarController.swift; p=hidden/Common/Preferences.swift; if grep -q "addLocalMonitorForEvents(matching: .mouseMoved)" $f && grep -q "RunLoop.main.add(timer, forMode: .common)" $f && grep -q "let dwell = Preferences.hoverToExpandDelay" $f && grep -q "guard pointerVisitedBarSinceExpand, pointerLeftTimer == nil" $f && grep -q "if isShowingOwnMenu || defersCollapseApartFromPointer" $f && grep -q "static let defaultHoverToExpandDelay: TimeInterval = 0.3" $p && swiftc -parse $f && swiftc -parse $p; then echo "hover wiring present"; else echo "hover wiring missing"; exit 1; fi
Exit: 1
Output:
hover wiring missing
Verdict: RED, as expected

Broke: sed -i '' 's/if isShowingOwnMenu || defersCollapseApartFromPointer/if isShowingOwnMenu/' hidden/Features/StatusBar/StatusBarController.swift (changed: hidden/Features/StatusBar/StatusBarController.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
```

```
Command: bash scripts/check.sh
Exit: 0
Output:
check: all clear
Verdict: PASS
```

## Hand check

On a build of this branch, installed on macOS 15.7.7 with `hoverToExpandDelay` 0 and `collapseWhenPointerLeaves` true: see the PR description for what was tried.

## Not proven

- The author's machine has no Xcode, so `scripts/test.sh` (build and both test schemes, including the new preference tests) was not run locally. CI on this PR builds and tests both schemes.
- No unit test drives `NSEvent` monitors or the timers, so the check above proves the wiring is present, not the timing.
