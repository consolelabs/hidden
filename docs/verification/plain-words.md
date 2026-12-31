# Verification: words that agree, and a report form for users

The arrow's menu, the search panel, the note for a full menu bar, "Make room for icons" and About use the same words for the same thing and lead somewhere. "Report a problem" opens a form for users with the versions filled in.

## Green

CI run 52954703118:

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar                   96.7     90.0    186.7    1081       0  ok
Hidden Bar App Store         59.2     29.7     88.9     707       0  ok
Verdict: PASS

`LocaleCoverageTests` is part of it: all 16 languages have the same keys, translated, with the same placeholders.

## Negative control

A branch that was never meant to merge broke each part: the old key P and no check mark in the menu, a Settings button that does nothing, a note that always names a hotkey, a link to the form for tasks, and the link to the limits on macOS 26 too. CI run 52956275224, direct build:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar   build_s 63.9   test_s 76.2   passed 1076   failed 5
PalettePanelTests test_engineUnavailable_showsTheEdgeStateAndOpensSettings
SettingsWindowTests test_about_limitsLinkIsForMacOS27
SettingsWindowTests test_about_reportLinkFillsInTheVersions
SettingsWindowTests test_arrowMenu_namesSettingsAndChecksAutoHide
SystemOverflowTests test_arrowNote_namesTheShortcutOnlyWhenSet
Verdict: RED, as expected

## Live (macOS 27.2.1 in a VM, Debug build with this change), one run each

| Step | Seen |
|---|---|
| Right-click on the arrow | "Settings…" with ⌘, and "Hide Icons Again Automatically" with a check mark |
| Click that item, open the menu again | no check mark, the stored setting is off |
| The same menu in German | both items translated |
| "Report a problem" in About | Safari opens github.com, which asks to sign in first |

The panes and the states of the search panel in the pictures of the pull request were drawn by the app itself with `-settingsSnapshotDir`, in the same VM. GitHub reads `problem.yml` without an error.

## Not proven

- The filled-in form was not seen: GitHub shows it only after sign-in, and only once the file is on develop. A test checks the address, and the names in it are the ids of the fields in `problem.yml`.
- The two buttons of the search panel were not clicked live; tests press them.
- The note for a full menu bar was not brought up live.
- Languages other than English and German were not looked at, and no native speaker read the new texts.
- macOS 26 and the App Store build were not looked at live.
