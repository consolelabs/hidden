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
- The default still keeps a pointer passing through from expanding the bar. A pointer passing through the bar still does not expand it: the timer is cancelled on the first move out of the band, and the band is checked again when the timer fires.

