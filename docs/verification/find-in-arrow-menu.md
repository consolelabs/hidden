# Verification: Find a Hidden Icon without a shortcut, one line for each name

The menu of the arrow has "Find a Hidden Icon…" wherever the search works, also before a shortcut is set. In the list of the panel each name takes one line.

## Red, before the change (the negative control)

The tests were pushed first, with the old rule for the menu and the old label. CI run 52961133775, direct build:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar   build_s 44.7   test_s 53.2   passed 1078   failed 2
PaletteSettingsTests test_arrowMenu_offersFindBeforeAShortcutIsSet
PalettePanelTests test_names_takeOneLine: ("48.0") is not less than ("20.0") - Passwords Vault: one line
Verdict: RED, as expected

## Why the name broke

A label made from an attributed string gives way at priority 250, the bundle id under it at 750. So the name got only the width of the bundle id: 97.5 pt for "Passwords Vault", which needs 109.5. The string had no paragraph style, so it wrapped, whatever the label said. Measured with the same views laid out outside the app; with both repaired the name is 109.5 pt wide and 16 pt high.

## Green

CI run 52963914775, this branch with develop (712 to 714 included):

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar                   54.7     67.8    122.5    1094       0  ok
Hidden Bar App Store         85.1     30.0    115.1     712       0  ok
Verdict: PASS

## Live (macOS 27.2.1 in a VM, Debug build), one run each

The build held this change and the one for Settings > Icons, before 712 and 714 came in, so the other items of the menu still have their old words.

| Step | Seen |
|---|---|
| Menu of the arrow, no shortcut stored | "Find a Hidden Icon…" without a key |
| Click it without the permission | the panel says "Hidden Bar needs Accessibility access", with Open System Settings |
| Click it with the permission | the list, "Passwords Vault" in one line, a very long name cut with dots |
| A shortcut stored, the app started again | the item shows ⌥⌘K |
| The same in dark and in German | as before |

## Not proven

- macOS 26 and the App Store build were not looked at live. A test checks that the item is not made without the native engine, and `MenuBarEngineFactory` decides that as before.
- The shortcut was written into the stored settings, not recorded in Settings.
- Seen and not changed: in German the hints under the list are wider than the panel, so the last word is cut.
