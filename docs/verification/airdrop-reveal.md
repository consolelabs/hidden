# Verification: show all icons during AirDrop

On macOS 27, hiding icons also hides AirDrop's Accept and Decline banner (#699).
"Show all icons during AirDrop" in Advanced (off by default) opens the bar while
an AirDrop is in progress, then puts it back.

External target: OS UI (AirDrop)

## Before

Hidden Bar 1.15.0 (direct), macOS 27.3.1 (26C91), collapsed bar, AirDrop sent from
another device: the Mac gets the request, no banner shows. Quitting Hidden Bar
makes the banner of the same request appear.

## The signal

`pmset -g assertionslog` during a request showed `sharingd` take a
`PreventUserIdleSystemSleep` assertion named `AirDrop` and release it when the
request ended. A prototype that read the same assertion once a second through
`IOPMCopyAssertionsByProcess` saw a real incoming request start at 55.1 s and end
at 63.1 s.

## Unit tests

```text
Command: scripts/test.sh --unit-only
Exit: 0
Output:
Hidden Bar                   15.9     10.4     26.3     679       0  ok
Hidden Bar App Store         15.9     10.7     26.6     687       0  ok
Verdict: PASS
```

## Negative control

Each row breaks one line of `NativeVisibilityEngine.swift` in a copy of the tree
and runs `scripts/test.sh --unit-only --scheme direct`.

| Broken | Test that failed |
|---|---|
| Presentation mode check | `testPresentationModeIgnoresAirDrop` |
| Polling only while icons are hidden | `testAirDropIsPolledOnlyWhileIconsAreHiddenAndTheSwitchIsOn` |
| A manual change cancels the restore | `testChangingTheBarDuringAirDropCancelsTheRestore` |
| A bar in use is not closed | `testABarInUseClosesOnlyOnceItIsFree` |
| No new restriction during a transfer | `testASettingsChangeDuringAirDropKeepsTheBannerShown` |

The first one in full:

```text
Command: scripts/test.sh --unit-only --scheme direct
Exit: 1
Output:
Hidden Bar                   12.0     20.9     32.9     678       1  TESTS FAILED (direct-test.log)
Verdict: RED, as expected
```

## Not proven

- External target OS UI (AirDrop) was unavailable: a real transfer needs a second
  Apple device, and none was at hand after this build was made. The signal was
  measured earlier with a prototype, and the engine is covered by unit tests only.
- Whether an outgoing AirDrop takes the same assertion. If it does, the bar also
  opens while sending.
- A request that starts and ends between two polls (one second) is missed.
