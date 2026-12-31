# Verification: Icons marks an app that macOS keeps hidden

macOS 27 hides an app that runs from outside `/Applications`, whatever its section says. The row of such an app in Settings > Icons now has a warning mark, and its checkbox and popup are off. A click on the mark says why and what helps, with a button Show in Finder. The stored section is not changed. With the pause switch in Advanced on, the section works, so the row looks as before.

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

## Not proven

- The live row with a real app from outside `/Applications`: not run yet.
