# Verification: the Icons tab opens without building every row

Settings > Icons built and laid out one row per known app on the click. About 8 rows are visible at once; the Mac it was reported on has 77. The list now puts only the rows near the visible part in place, and a spacer above and below keeps the scroll height.

## Where the time went

Milliseconds from the click (`select(.menuBarApps)`, animated) to the pane drawn. Medians of 5 fresh processes per cell, old and new interleaved. Mac mini, macOS 27.3.1, load 24 to 44 (a busy machine), `-Onone` builds. "77" is the real table of that Mac, "50" a fixture of installed apps.

| Part | 77 first, old | 77 first, new | 77 second, old | 77 second, new | 50 first, old | 50 first, new | 50 second, old | 50 second, new |
|---|---|---|---|---|---|---|---|---|
| Read the items | 24 | 28 | 14 | 11 | 21 | 18 | 9 | 9 |
| Accessibility calls | none | none | none | none | none | none | none | none |
| App icons | 28 | 7 | 0 | 0 | 17 | 5 | 0 | 0 |
| Build the rows | 247 | 52 | 0 | 0 | 189 | 46 | 0 | 0 |
| Layout and drawing | 564 | 87 | 276 | 46 | 397 | 88 | 182 | 49 |
| Window resize animation | 214 | 217 | 216 | 213 | 211 | 213 | 212 | 216 |
| Total | 1071 | 394 | 512 | 272 | 865 | 370 | 402 | 274 |
| Total, range | 1044-1192 | 356-434 | 476-594 | 263-278 | 712-1006 | 351-385 | 379-446 | 266-279 |

- Parts are medians of their own, so a column need not add up to its total.
- One click asks for a refresh 4 times, but the rows were already built once: the repeats cost 2 to 3 ms each.
- The pane makes no Accessibility call: it reads the stored table, then names and icons through Launch Services.
- About took 256 to 283 ms before and 232 to 248 ms after (medians); about 215 ms of that is the same resize animation.

The timings come from a throwaway harness, not in this PR: the app's own sources with timers added, compiled with its own bundle id, no status item and no preference writes. `Hidden Bar.app` was not started.

## Same content, order and look

- Old and new windows drawn side by side (50 apps; light and dark; overlay and always-visible scrollers; list top, middle, end and back at the top): 16 of 16 images have identical pixels.
- 175 Tab presses, simulated in the harness with buttons forced to accept the keyboard: the same controls in the same order, wrap included.

## Negative control: the new test on the old code

[CI run 51624520894](https://github.com/consolelabs/hidden/actions/runs/51624520894) built commit e09b291: `develop` plus the new tests, without the fix. The first attempt got no runner for this scheme; this is the rerun. 1026 tests passed and 1 failed. Trimmed to the lines that matter.

```
Command: scripts/test.sh --scheme direct
Exit: 1
Output:
HiddenTests/MenuBarAppIdentityTests.swift:256: error: -[HiddenTests.MenuBarAppsPaneTimingTests test_longList_buildsOnlyTheRowsNearTheVisiblePart] : XCTAssertLessThan failed: ("77") is not less than ("25") - a click builds the rows near the visible part, not all 77
Hidden Bar                   43.8     43.8     87.6    1026       1  TESTS FAILED (direct-test.log)
Verdict: RED, as expected
```

## Green: with the fix

[CI run 51624603460](https://github.com/consolelabs/hidden/actions/runs/51624603460), the full suite.

```
Command: scripts/test.sh --scheme direct
Exit: 0
Output:
Hidden Bar                   69.3     70.3    139.6    1027       0  ok
Verdict: PASS
```

```
Command: scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar App Store         49.4     25.7     75.1     670       0  ok
Verdict: PASS
```

## Not proven

- The shipped app was not clicked by hand. The harness calls the code a click runs, in a transparent window.
- VoiceOver was not tried. Rows far from the visible part are not in the view tree until the list scrolls or keyboard focus gets near them.
- A hung app was not simulated. That it cannot hold the list comes from reading the code: the pane calls no other app.
