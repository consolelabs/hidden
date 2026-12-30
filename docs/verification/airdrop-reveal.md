# Verification: show all icons during AirDrop

On macOS 27, hiding icons also hides AirDrop's Accept and Decline banner (#699).
"Show all icons during AirDrop" in Advanced (off by default) opens the bar while
an AirDrop is in progress, then puts it back.

External target: OS UI (AirDrop)

## Before

On my Mac (macOS 27.3.1, 26C91, Hidden Bar 1.15.0 direct), I got the request
but couldn't see Accept or Decline while the bar was collapsed. As soon as I
quit Hidden Bar, the same request showed up. Nobody had to send it again.

## The signal

`pmset -g assertionslog` during a request showed `sharingd` take a
`PreventUserIdleSystemSleep` assertion named `AirDrop` and release it when the
request ended. A prototype that read the same assertion once a second through
`IOPMCopyAssertionsByProcess` saw a real incoming request start at 55.1 s and end
at 63.1 s.

## Sending and receiving on macOS 27.3.1

I tried it both ways with my iPhone. **Sending triggers the same assertion.**
I can't tell the direction from those three fields, so the switch can show
all icons while sending too.

I ran this branch's monitor on its own, checking once a second. I also
sampled the same assertion every 100 ms to catch shorter transfers.

| Transfer | Approximate time the assertion was present | One-second monitor |
|---|---:|---|
| iPhone to Mac, photo | 0.2 s | Missed it |
| Mac to iPhone, 32 MiB ZIP | 6.0 s | Saw the start and end |
| iPhone to Mac, same ZIP | 2.2 s | Saw the start and end |
| Mac to iPhone, same ZIP again | 2.1 s | Saw the start and end |
| Mac to iPhone, cancelled a 256 MiB ZIP | 6.6 s | Saw the signal clear after cancellation |

The first four arrived. The ZIP matched byte for byte after the round trip.
Both devices use my Apple Account, so I didn't get an Accept or Decline prompt.

I had my workaround running alongside the monitor. It quit Hidden Bar 1.15.0
and reopened it all five times, including about 1.7 seconds after the
assertion cleared on cancellation. The two timers run independently.
The workaround caught the photo between the other monitor's checks.
This PR keeps Hidden Bar running.

## Unit tests

```text
Command: scripts/test.sh --unit-only
Exit: 0
Output:
Hidden Bar                    5.7      9.4     15.1     685       0  ok
Hidden Bar App Store          5.5      9.4     14.9     693       0  ok
Verdict: PASS
```

I reproduced these six cases with failing tests first. They now pass in both builds.

- Only the AirDrop sleep assertion from `sharingd` counts. A different or missing type is ignored.
- Closing Notification Center waits for AirDrop before collapsing the bar.
- Turning the switch off stops reading assertions even if an open menu delays restoration.
- Presentation mode stops polling. Polling resumes afterward if icons are hidden.
- An icon search finishes before AirDrop releases its restriction.
- A failed read gets one retry. Two consecutive failures restore the previous view.

I also checked a request already in progress when hiding starts and a second
one arriving while a menu is open. The bar goes back to its original state once.

On macOS 27.3.1, I ran the monitor on its own with no transfer. It read the
system assertions twice and stopped when I cleared its callback.

## Negative control

Before the follow-up fixes, each row broke one line of `NativeVisibilityEngine.swift`
in a copy of the tree and ran `scripts/test.sh --unit-only --scheme direct`.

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

- External target OS UI (AirDrop) was unavailable: my devices accepted automatically.
  I still need a sender on another Apple Account to check Accept and Decline
  with this build, with the workaround turned off.
- I tested the monitor live and the bar behavior in unit tests. I haven't
  tested the full app with a real transfer yet.
