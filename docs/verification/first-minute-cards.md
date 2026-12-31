# Verification: the first minute in General

From macOS 27.3 on, the card, the row and the two notes that ask for the permission use Apple's name for it. While no app is hidden, the green card says so.

## Red, the negative control

The same tests with the change unplugged (name fixed to "Accessibility", card always "working"). CI run 52961307011:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar                   69.0     85.7    154.7    1095       4  TESTS FAILED
test_statusCard_nothingHiddenCoversNoTrouble: ("working") is not equal to ("nothingHidden")
testWordingFollowsTheMacOSVersion: ("accessibility") is not equal to ("protectionOverride") - 27.3
test_nothingHidden_offersIconsOnlyWhenItHasApps: ("nil") is not equal to ("Optional("Choose Icons…")")
test_permission_cardAndRowUseTheNameOfThisMacOS: ("Hidden Bar needs Accessibility access") is not equal to ("Allow Hidden Bar to read the menu bar")
Verdict: RED, as expected

## Red, two repairs after the review

The two new tests without their repairs. CI run 52967601240, macOS 27.0.1:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar                   68.5    105.2    173.7    1101       2  TESTS FAILED
test_separator_anUnreadableListSaysNothing: XCTAssertFalse failed
test_nothingHidden_looksAgainAfterTheDock: XCTAssertNotNil failed - NSWindowDidDeminiaturizeNotification
Verdict: RED, as expected

- An empty list of menu bar items was not read, because the clock is always in it. The card then no longer says that nothing is hidden.
- The look every 2 seconds ends while the window is in the Dock. A first form of the Dock test, with a real trip to the Dock and back, passed without the repair: on that macOS the view appears anew by itself. The repair is for a macOS where it does not, so the test also asks the notification alone to start the looks.

## Green

CI run 52967623745, on the last commit that changes code:

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar                   79.9    104.8    184.7    1106       0  ok
Hidden Bar App Store         68.2     31.8    100.0     719       0  ok
Verdict: PASS

## The name

Read from the system files of macOS 27.3.1 (26C91), `SecurityPrivacyExtension.appex`, key `ACCESSIBILITY`: "System & App Protection Override". The button of the dialog is `ACCESSIBILITY_BYPASS_ALLOW`, "Allow System & App Protection Override", and each line has "OK". The same file has them in all 16 languages, and the app uses those words. The steps, OK on each line and then Allow, are those of the picture in issue 692.

## Live (Release build in VMs)

| What | macOS | Tries | Seen |
|---|---|---|---|
| Start without settings | 27.3 beta (26C5035r) | 1 | "Nothing is hidden yet" and "Choose Icons…" within 4 s |
| "Choose Icons…" | same | 1 | Icons opens, with apps in the list |
| An app set to Hidden, then to Visible, in Icons | same | 3 of 3 | "Hidden Bar is working", then "Nothing is hidden yet" again |
| Permission taken away | same | 1 | the card and the row with the new name |
| Start without settings | 26.6.2 | 1 | "Nothing is hidden yet", names the separator, no button |
| An icon appears on the hidden side while General is open | 26.6.2 | 3 of 3 | before the second commit the card stayed; with it, the card had changed when looked at after 3.5 s |

The builds also held the other pull request of this order (the start at login). The row for the second commit ran with exactly that change.

## Not proven

- The two repairs after the review ran only in tests, not in a VM.
- The page and the dialog of macOS 27.3 were not seen live. The VM has a beta of 27.3 that still says "Device Control and Data Access", and the VM with a beta of 27.4 stood in its setup. So a user of such a beta reads a name that is not there.
- Whether the page needs a switch turned on before the dialog comes.
- Macs with 27.0 to 27.2 keep the text of today, "Accessibility", although Apple's page has the other name there.
- macOS 26 with several displays: an icon on a display further left counts as hidden, so the card is then the one of today.
- On macOS 26 the system still lists an icon after its app quit. The card then stays at "working" until Hidden Bar starts again.
- The App Store build, Arabic from right to left, and a ⌘-drag by hand. No native speaker read the new texts.
