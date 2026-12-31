# Verification: no Settings window at login

macOS marks the open event of a login item (`keyAELaunchedAsLogInItem`). The app reads the mark at the start and then leaves Settings closed. Without the mark, or without an event, the window opens as before.

## Red, the negative control

The same tests with the change unplugged. CI run 52961512879:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar                   75.4     93.9    169.3    1089       5  TESTS FAILED
test_launch_opensNoWindowAtLogin: XCTAssertTrue failed
test_showWindowSwitch_standsUnderOpenAtLogin: ("["isAutoStart", "alwaysHiddenSectionEnabled"]") is not equal to ("["isAutoStart", "isShowPreferences"]")
test_everyOldSwitch_stillWritesItsKey: no control writes isShowPreferences any more
test_group_hasItsRowsAndFootnote: the long text is behind the ? button
test_group_saysHowItWorks: still stands in General
Verdict: RED, as expected

## Green

CI run 52964518802:

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar                   97.2     83.6    180.8    1094       0  ok
Hidden Bar App Store         67.0     24.4     91.4     712       0  ok
Verdict: PASS

## Live (Release build, macOS 27.3 beta 26C5035r in a VM)

"Open Hidden Bar at login" was turned on in General, "Show this window when Hidden Bar opens" was on. The windows were read through Accessibility.

| Start | Tries | Settings window |
|---|---|---|
| Restart of the Mac, macOS logs in and starts the app | 3 of 3 | none |
| By hand: `open` twice, once from Finder | 3 of 3 | opens |
| Control: released 1.13.1, same login item, restart | 1 of 1 | opens |

- After the first restart Sparkle asked once whether to look for updates, as it does at the second start of any new install. That is a window of its own and not changed here.
- The ? button beside "Presentation mode" opened its text once, with all lines.
- The build also held the other pull request of this order (the cards).

## Not proven

- macOS 26 and the App Store build at a real login: tests only.
- A login with the arrow missing (712), and a login where macOS also opens the apps of the last session again.
- A login item added by hand in System Settings instead of the switch in the app.
