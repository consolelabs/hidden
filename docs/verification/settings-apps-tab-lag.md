# Verification: the Icons tab opens without building every row

Settings > Icons built and laid out one row per known app on the click. About 8 rows are visible at once; the Mac it was reported on has 77. The list now puts only some rows in place: those near the visible part, those around the keyboard focus, and the first and the last. Gaps stand in for the rest.

## Where the time went

Milliseconds from the click (`select(.menuBarApps)`, animated) to the pane drawn. Medians of 5 fresh processes per cell, old and new interleaved. Mac mini, macOS 27.3.1, load 17 to 33, `-Onone` builds. "77" is the real table of that Mac, "50" a fixture of installed apps.

| Part | 77 first, old | 77 first, new | 77 second, old | 77 second, new | 50 first, old | 50 first, new | 50 second, old | 50 second, new |
|---|---|---|---|---|---|---|---|---|
| Read the items | 19 | 17 | 9 | 8 | 15 | 14 | 6 | 9 |
| Accessibility calls | none | none | none | none | none | none | none | none |
| App icons | 28 | 5 | 0 | 0 | 16 | 3 | 0 | 0 |
| Build the rows | 170 | 38 | 0 | 0 | 136 | 35 | 0 | 0 |
| Layout and drawing | 506 | 72 | 230 | 41 | 312 | 73 | 154 | 44 |
| Window resize animation | 217 | 211 | 217 | 210 | 214 | 213 | 214 | 214 |
| Total | 941 | 342 | 463 | 261 | 689 | 342 | 378 | 267 |
| Total, range | 878-1018 | 338-346 | 440-514 | 258-270 | 666-883 | 336-352 | 363-378 | 260-274 |
| Rows built | 77 | 14 | 0 | 0 | 50 | 13 | 0 | 0 |

- Parts are medians of their own, so a column need not add up to its total.
- One click asks for a refresh 4 times, but the rows were already built once: the repeats cost 2 to 3 ms each.
- The pane makes no Accessibility call: it reads the stored table, then names and icons through Launch Services.
- About took 248 to 267 ms before and 231 to 238 ms after (medians); about 215 ms of that is the same resize animation.

The timings come from a throwaway harness, not in this PR: the app's own sources with timers added, compiled with its own bundle id, no status item and no preference writes. `Hidden Bar.app` was not started.

## Same content, order and look

- Old and new windows drawn side by side (50 apps; light and dark; overlay and always-visible scrollers; list top, middle, end and back at the top): 16 of 16 images have identical pixels.
- 251 Tab and 251 Shift+Tab presses on 77 apps, simulated in a harness with buttons forced to accept the keyboard: the same controls in the same order as the old code, wrap included.
- Shift+Tab into the list with 4 to 77 wrapped names, at 3 scroll positions: 0 of 27 cases go blank. Accessibility children are in visual order after a jump and a scroll up.
- 800 random steps (scroll, focus, Tab, edit, remove, tab switch): no blank part and no row out of order.

## Negative control 1: the row count on the old code

[CI run 51624520894](https://github.com/consolelabs/hidden/actions/runs/51624520894) built commit e09b291: `develop` plus the new tests, without the fix. The first attempt got no runner for this scheme; this is the rerun. 1026 tests passed and 1 failed. Trimmed to the lines that matter.

```
Command: scripts/test.sh --scheme direct
Exit: 1
Output:
HiddenTests/MenuBarAppIdentityTests.swift:256: error: -[HiddenTests.MenuBarAppsPaneTimingTests test_longList_buildsOnlyTheRowsNearTheVisiblePart] : XCTAssertLessThan failed: ("77") is not less than ("25") - a click builds the rows near the visible part, not all 77
Hidden Bar                   43.8     43.8     87.6    1026       1  TESTS FAILED (direct-test.log)
Verdict: RED, as expected
```

## Negative control 2: Shift+Tab before the last fix

[CI run 51633311958](https://github.com/consolelabs/hidden/actions/runs/51633311958) built commit 350abe8: the app code of a884916, where the built rows were one block placed by estimated heights, plus the two keyboard tests. Both failed, 1027 passed. Trimmed: 2 of 7 failure lines, class name and the long list cut.

```
Command: scripts/test.sh --scheme direct
Exit: 1
Output:
MenuBarAppIdentityTests.swift:293: error: test_longList_tabAndShiftTabReachEveryRowInOrder : XCTAssertEqual failed: ("["pinnedSections.com.test.app15", ...
MenuBarAppIdentityTests.swift:316: error: test_longList_shiftTabWithWrappedNamesKeepsTheFocusedRowInView : XCTAssertEqual failed: ("nil") is not equal to ("Optional("pinnedSections.com.test.app76")") - the focus fell out of the list
Hidden Bar                   71.9     70.0    141.9    1027       2  TESTS FAILED (direct-test.log)
Verdict: RED, as expected
```

## Green: with the fix

[CI run 51633318205](https://github.com/consolelabs/hidden/actions/runs/51633318205), the full suite on commit 894ccfd. The App Store scheme passed too: 670 tests, 0 failed.

```
Command: scripts/test.sh --scheme direct
Exit: 0
Output:
Hidden Bar                   74.7     67.2    141.9    1029       0  ok
Verdict: PASS
```

## Not proven

- The shipped app was not clicked by hand. The harness calls the code a click runs, in a transparent window.
- VoiceOver was not tried. Rows that are not in place are not in the accessibility tree until the list scrolls or the focus gets near.
- With wrapped names the list still grows a little while scrolling, as rows get their real height.
- A hung app was not simulated. That it cannot hold the list comes from reading the code: the pane calls no other app.
