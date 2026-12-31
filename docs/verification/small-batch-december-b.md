# Verification: five small repairs

1. "Choose Icons…" shows only when the list in Icons holds an app. The row for the macOS items alone does not count.
2. The look every 2 seconds (separator engine) starts only while the Settings window shows.
3. macOS 27 with Pinned sections off: the card in General changes as soon as a read finds an app on the other side of the arrow. It follows the signal of the catalog, which exists already.
4. The comment on the find shortcut says that the menu of the arrow works without it. No behavior.
5. The key hints at the bottom of the search panel show in full in all 16 languages: still two lines, three hints and one where three fit, else two and two.

## How the tests ran

In a VM with macOS 27.2.1, only the tests this change touches. The VM has no Xcode, so the tests were built outside, copied in with the XCTest frameworks of Xcode, and run inside the app by a small loader that is not in the repository. The full suites run in the CI of the pull request.

## Red, the tests without the repairs (the negative control)

Command: SettingsWindowTests (3 tests) and PalettePanelTests/test_keyHints_fitInEveryLanguage, in the app host in the VM
Exit: 1
Output:
test_nothingHidden_offersIconsOnlyWhenItHasApps: XCTAssertNil failed: "Choose Icons…" - the row for the macOS items is no app to choose
test_nothingHidden_aClosedWindowStartsNoTimer: XCTAssertNil failed - NSWindowDidDeminiaturizeNotification, NSApplicationDidUnhideNotification
test_nothingHidden_looksAgainAfterTheDock: XCTAssertNil failed - still in the Dock (both notifications)
test_keyHints_fitInEveryLanguage: "Always hide" is cut in de, es, fr, hr, it, pl, tr, uk; Ukrainian had 36 of 113.5 pt
ran 4 failures 21
Verdict: RED, as expected

The test for the third repair, with only its observer taken out:

Command: SettingsWindowTests/test_nothingHidden_cardFollowsTheReadsWithoutPinnedSections, in the app host in the VM
Exit: 1
Output:
XCTAssertEqual failed: ("nothingHidden") is not equal to ("working")
ran 1 failures 1
Verdict: RED, as expected

The test of the key hints also counts the hints on the first line: three in English, two in German. With the panel forced to two and two:

Command: PalettePanelTests/test_keyHints_fitInEveryLanguage, in the app host in the VM
Exit: 1
Output:
XCTAssertEqual failed: ("2") is not equal to ("3") - en: hints on the first line
ran 1 failures 1
Verdict: RED, as expected

## Green, with the repairs

Command: the five tests above, and test_nothingHidden_separatorEngineLooksAgain, test_nothingHidden_cardFollowsTheFirstHiddenApp, test_keyHints
Exit: 0
Output:
ran 8 failures 0
After the review, the three tests it changed: ran 3 failures 0
Verdict: PASS

## Live (Debug build, macOS 27.2.1 in a VM)

| What | Build | Tries | Seen |
|---|---|---|---|
| Pinned sections off, General open, ⌘-drag an icon left of the arrow, click the arrow | before | 1 | the icon is gone, the card still says "Nothing is hidden yet" 4 s later |
| The same | after | 3 of 3 | "Hidden Bar is working" in the picture taken about 1 s after the click |
| The icon dragged back, click the arrow | after | 3 of 3 | "Nothing is hidden yet" in the picture taken about 1 s after the click |
| The search panel in German, one hidden and one always-hidden app | after | 1 | all four hints in full, on two lines |

In these rows an old table of pinned sections was stored too, as after switching the feature off.

Not seen live: repairs 1 and 2 (tests only), macOS 26, macOS 27.3 and later, and the panel in the other 15 languages (the test lays out all 16).
