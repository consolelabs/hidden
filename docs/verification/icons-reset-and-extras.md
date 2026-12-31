# Verification: Icons asks before a reset and explains the macOS extras row

Reset in Settings > Icons asks first and says how many apps lose their section. The row "macOS extras (Focus, Now Playing...)" has the warning mark while "Pause hiding" in Advanced is off, with a note and a button that opens Advanced. The row stays usable, and its name is translated.

## Red, before the change (the negative control)

The tests were pushed first, with the three behaviours still missing: no question, no button for Escape, no mark on the extras row. CI run 52960975176, direct build:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar   build_s 68.9   test_s 80.1   passed 1078   failed 3
test_menuBarApps_popupsAndResetWriteThePinnedTable: "Cancel loses nothing"
test_menuBarApps_resetQuestion_returnAndEscapeAreCancel: ["Cancel"] is not equal to ["Cancel", "Cancel"]
test_menuBarApps_extrasRowHasTheMarkAndStaysUsable: nil is not equal to "macOS extras (Focus, Now Playing...): macOS hides these items"
Verdict: RED, as expected

The second one shows that Escape does nothing in an NSAlert once Cancel has Return. That is why the question has a button nobody sees.

## Green

CI run 52963933130, this branch with develop (712 to 714 included):

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar                   65.0     74.5    139.5    1095       0  ok
Hidden Bar App Store         52.2     30.5     82.7     713       0  ok
Verdict: PASS

`LocaleCoverageTests` is part of it: the 8 new texts are in all 16 languages, with the same placeholders.

## Live (macOS 27.2.1 in a VM, Debug build), one run each

The build held this change and the one for "Find a Hidden Icon", before 712 and 714 came in.

| Step | Seen |
|---|---|
| Reset with 2 apps Hidden, 1 Always hidden, the others Visible | a sheet: "The sections you picked for 3 apps are lost." |
| Return, then Reset again and Escape | the sheet closes both times, the stored sections are the same |
| Show All Apps (German) | all stored sections are Visible, the three icons come back |
| Reset once more | no question |
| Mark of the extras row, Open Advanced | the note, then the Advanced tab |
| "Pause hiding" switched on in Advanced, back to Icons | no mark |
| The accessibility tree | "macOS extras (Focus, Now Playing...): macOS hides these items", in German too |

## Not proven

- Focus, Now Playing or a Live Activity was not started in this check. That macOS hides them, and that the switch keeps them, was measured before: `docs/macos27-known-limits.md`.
- On the test machine Siri has a row of its own in the list. The note names Siri as the page of known limits does; whether that row's icon stays was not checked.
- VoiceOver itself was not turned on.
- macOS 27.3 was not looked at live. The list does not exist on macOS 26 or in the App Store build.
- Languages other than English and German were not looked at, and no native speaker read the new texts.
