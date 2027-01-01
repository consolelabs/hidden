# Verification: a floating bar for icons that do not fit

An opt-in setting (direct build, off by default). A click on the arrow or the
shortcut expands the bar as before; the items macOS could not fit then appear in
a row below it, and a click presses the real item over Accessibility.

Before macOS 27 the row reads each item's own window, which on macOS 26 belongs
to Control Center. It waits until every app reports its item where that window
is: right after an expand some still give the old place. macOS 27 has none: one
MenuBarAgent window draws every item. There the row compares the frame each app
reports with MenuBarAgent's own cells, and uses pictures cut from that window
the last time the item was drawn.

## Tests

```text
Command: scripts/test.sh --allow-app-host --serial
Exit: 0
Output:
Hidden Bar                    3.4     39.1     42.5    1114       0  ok
Hidden Bar App Store          1.3     22.5     23.8     741       0  ok
Verdict: PASS
```

That is the full suite, app-hosted tests included, on macOS 27.0. The Mac's owner
asked for it to run there instead of in a VM.

## Negative control

`scripts/negative-control.sh` made the scan trust an item's reported frame
without a MenuBarAgent cell to back it.

```text
Command: scripts/test.sh --unit-only --scheme direct
Exit: 1
Output:
Hidden Bar                    5.2     22.3     27.5     729       1  TESTS FAILED (direct-test.log)
Verdict: RED, as expected
```

The script restored the file and the suite was green again (exit 0). The same
script, told to stop waiting for late apps before macOS 27, gave 731 passed and
2 failed: RED, as expected.

## On a real menu bar: macOS 27

macOS 27.0 (26A428), Mac mini, two 1920 x 1080 displays without a notch,
Debug-Direct build signed ad hoc, run from /Applications. The front app had long
menus, or a fixture app added 24 items, to use up the room.

| Check | Result |
| --- | --- |
| 24 fixture items, 14 too many | Row lists T24 to T11: exactly those, in bar order |
| Everything fits | No row |
| 10 real items from 6 apps left out | All 10, own pictures, in bar order, no others |
| Click on an item with a menu, and on one with a popover | Its own menu or popover opened |
| Click on the item of 4 of those apps | 3 panels opened; the fourth opened the same window as a real click on its icon |
| Escape, click elsewhere, arrow | Row closes; the arrow then collapses the bar |
| Space typed right after the row opens | Nothing is pressed; Right then Return presses the first item |
| Right-click on a fixture item | Refused, marked red: it offers no separate menu to Accessibility |
| 18 opens and closes in a row | Footprint 43 MB before and after; no panel object left in the heap |
| Idle, setting on | Under 0.01 s of CPU in 10 s |
| Click to row on screen | 452 to 629 ms, median 475, over 18 runs |

Two defects showed up only here and are fixed: an open popover was listed as one
more item, and one item changing width threw away the pictures of all of them.

The opening time is mostly deliberate: the scan waits 0.3 s for macOS to settle
the expanded bar, then wants two equal readings.

## On a real menu bar: macOS 26 with a notch

macOS 26.6 (25G72), MacBook Air M5, built-in 2560 x 1664 display, the same code
as a signed copy with its own bundle id. Two of its owner's icons were behind the
notch, or six with a fixture app. A run counts only if nobody touched the Mac.

| Check | Result |
| --- | --- |
| Before the wait for late apps | Row in 9 of 18 opens, sometimes short of an icon |
| With it | Row in 54 of 54 opens (3 runs), always complete |
| First read of 18 traced opens | 11 still had an old place; the last app was right after 109 ms at most |
| Press to row on screen, 36 opens | 246 to 344 ms, medians 320 and 312 |
| Contents | The two real items; with the fixture all six, in bar order, no others |
| Pictures, with Screen Recording allowed | The items' own, about 0.1 s after the row, which then grows to fit |
| Click on a fixture menu and popover, and on a real panel | Each opened its own |
| Click on the other real item | Nothing visible, and the same without the row |
| Escape, click elsewhere, arrow | Row closes; Escape does not reach the front app |
| Space typed right after the row opens | Nothing is pressed |
| 6 and 7 fast clicks on the arrow | Bar and row end in the same state |
| Row left open past the auto-hide delay | Bar and row stay; the bar collapses 5 s after the row closes |
| Setting off | No row; arrow and auto-hide as before |
| Footprint after 36 opens | 43 MB |
| Idle, bar collapsed | No measurable CPU in 10 s |
| `scripts/test.sh --unit-only` there, before this fix | 730 direct and 738 App Store passed |

On both systems the row stays about half a second beside a menu it opened: the
press only returns then.

## Copies of the item windows on macOS 26

macOS 26 can leave a copy of every item window behind, not drawn. On the MacBook
Air above, the copies of the clock, Wi-Fi and Control Center lay exactly on the
real windows. The scan took the copy, so the row listed three icons that were in
plain sight. A drawn window within 3 points now wins. The copies of parked items
stay at the parked place; an item that still reports that place is now late, not
settled.

| Same bar, 4 copies on top of drawn windows | Row |
| --- | --- |
| Before | The items left out, plus clock, Wi-Fi and Control Center |
| After, 6 opens of 6 | Exactly the 3 items macOS left out |

"After" is the scan itself (`NotchOverflowController`, `SystemOverflowScan`)
built into a command line tool that pressed the arrow of the running app.
The built app then listed the same 3 items in 5 opens of 5, at a moment when the
bar had no such copies.

```text
Command: scripts/test.sh --unit-only --scheme direct, then --scheme appstore
Exit: 0
Output:
Hidden Bar                   18.0     14.9     32.9     734       0  ok
Hidden Bar App Store          9.2     10.2     19.4     742       0  ok
Verdict: PASS
```

`NotchOverflowMenuBuilderTests` needs the app as host, so here it ran in a bundle
of its own against the same source: 21 passed. With the drawn window no longer
preferred (negative control), `test_copyOfADrawnWindowDoesNotMakeItsItemLeftOut`
failed: RED, as expected.

## Pictures

They are in the pull request.

## Not proven

- macOS 14 and 15 with a notch: only built and unit tested. Items there have
  windows of their own app.
- On macOS 26: that no row shows when everything fits, and an item that changes
  width during the scan, which can still cancel the row.
- macOS 27.2 and later: not run. The « button's identifiers come from
  `scripts/overflow-probe`. If macOS leaves an item out of Accessibility, the row
  cannot list it.
- A notched Mac on macOS 27, a right-to-left menu bar and a 2x display: geometry
  is unit tested only.
- An item never drawn since Hidden Bar opened, or without Screen Recording, shows
  its app's icon. Several items of one app then look the same.
