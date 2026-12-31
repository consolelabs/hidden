# Verification: Icons marks an app that macOS keeps hidden

macOS 27 hides an app that runs from outside `/Applications`, whatever its section says. The row of such an app in Settings > Icons now has a warning mark, and its checkbox and popup are off. A click on the mark says why and what helps, with a button Show in Finder. The stored section is not changed. With the pause switch in Advanced on, the section works, so the row looks as before.

## Green run

CI of the pull request, run 52938107198, on the app code of this branch with develop merged in (later commits change documents and pictures only):

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar App Store         59.6     23.4     83.0     694       0  ok
Hidden Bar                   67.6     72.8    140.4    1062       0  ok
Verdict: PASS

## Negative control

Generated with `bash scripts/negative-control.sh`, the "negative control". The break treats a helper in a Library folder as an app the user can move. `unit.sh` runs `xcodebuild test -only-testing:HiddenBarTests/SettingsModelTests`.

Command: bash <scratch>/unit.sh
Exit: 65
Output:
	SettingsModelTests.test_hiddenByMacOS_tellsMovableAppsFromHelpers()
** TEST FAILED **
Test case 'SettingsModelTests.test_hiddenByMacOS_noteNamesAWayThatWorks()' passed on 'My Mac - xctest (2923)' (0.001 seconds)
Test case 'SettingsModelTests.test_hiddenByMacOS_tellsMovableAppsFromHelpers()' failed on 'My Mac - xctest (2923)' (0.506 seconds)
Verdict: RED, as expected

Broke: sed -i '' 's/, !parts\[..<app\].contains("Library") else/ else/' hidden/Features/Settings/SettingsModel.swift (changed: hidden/Features/Settings/SettingsModel.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).

## Downloaded and moved apps

Two tests were pushed before their repair. CI run 52943350182, direct build:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar                   72.0     84.3    156.3    1072       2  TESTS FAILED (direct-test.log)
Test case 'SettingsModelTests.test_hiddenByMacOS_showsNoGatekeeperFolderInFinder()' failed
SettingsWindowTests.swift:608: XCTAssertNil failed (test_menuBarApps_movedAppLosesItsMarkWhenTheWindowIsKeyAgain)
Verdict: RED, as expected

- An app opened from its download runs from a hidden Gatekeeper folder. Its note keeps the advice to move the app and has no Finder button.
- The Icons list is read again when the Settings window becomes key, so the mark of an app that was moved and opened again goes without a change of the tab.

Both came after the live check below and were not seen live.

## Live check (macOS 27.3 in a VM, Debug build of this branch)

Two apps ran from outside `/Applications`, both stored as Visible: Stats 3.1.6 from `~/Downloads`, and a small helper made for this test from `~/Library/Application Support`. One run of each step.

| Step | Seen |
|---|---|
| Pause switch off | neither icon in the menu bar; both rows with the mark, controls off, popup Hidden; every other row as before |
| Click on the mark of Stats | the note for an app that can be moved |
| Click on the mark of the helper | the note that names "Pause hiding" |
| Show in Finder for Stats | Finder shows `Downloads` with Stats selected |
| Stored sections while locked | both still Visible |
| Pause switch on | both icons in the menu bar; both rows as before, popup Visible |

Light, the app that can be moved:

![Light, note of an app that can be moved](icons-kept-hidden-row/light.png)

Dark, the helper:

![Dark, note of a helper](icons-kept-hidden-row/dark.png)

German, the helper:

![German, note of a helper](icons-kept-hidden-row/german.png)

## Not proven

- Reaching the mark with the Tab key, and VoiceOver reading its label: a test checks that the mark has the label and takes the focus, nobody pressed the keys.
- The two window tests ran in CI only, and not against a broken build.
- The pause switch was changed in the stored settings and the app started again, not clicked in Advanced while Icons was open.
- Languages other than English and German: the texts were not read by a native speaker.
