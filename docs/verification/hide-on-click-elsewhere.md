# Verification: hide icons when you click elsewhere

"Hide icons when you click elsewhere" in Settings > General, off by default. A click on the desktop, in another window or on empty menu bar space hides the icons, however they were shown.

## How the tests ran

In a VM with macOS 27.2.1 and Xcode 27.3, direct scheme, only the tests this change touches. The full suites of both schemes run in the CI of the pull request.

## Red (the negative control)

Without the change (the interface stays, so the tests compile; the logic, the row and the import key are out):

Command: RevealControllerTests, AppStoreMigrationTests, LocaleCoverageTests and two tests of SettingsWindowTests
Exit: 65
Output:
RevealControllerTests.test_clickElsewhere_hidesArrowExpansion failed
RevealControllerTests.test_clickElsewhere_withTheClickThatShows failed
SettingsWindowTests.test_hideOnClickElsewhereSwitch_inEveryBuild failed
AppStoreMigrationTests.testWhitelistCoversEveryPreferenceKeyTheAppDefines failed
Verdict: RED, as expected

test_clickElsewhere_leavesTheBarAlone checks that nothing hides, so it needs its own runs: once without the guards, once without the check of the clicked window's level.

Command: RevealControllerTests, without the guards
Exit: 65
Output:
test_clickElsewhere_leavesTheBarAlone, test_clickInNotch_isIgnored, test_emptyClickReveal_keepsPanelInteractiveUntilOutsideClick and test_gesturesDoNothingWhilePresenting failed
Verdict: RED, as expected

Command: RevealControllerTests, without the check of the window's level
Exit: 65
Output:
test_clickElsewhere_leavesTheBarAlone failed, 29 passed
Verdict: RED, as expected

Command: AutoCollapsePopupGuardTests, with isPanelUnderBar always false
Exit: 65
Output:
testClickedPanelUnderTheBarIsKnownWithoutItsOwner failed
Verdict: RED, as expected

After the review: icons shown by a scroll, with the setting on, while a popup, the camera or presentation mode holds the bar. The tests on the code before the repair:

Command: RevealControllerTests
Exit: 65
Output:
test_clickElsewhere_leavesTheBarAlone: ("1") is not equal to ("0") - a popup or the camera, shown by a scroll
test_clickElsewhere_leavesTheBarAlone: ("1") is not equal to ("0") - presenting, shown by a scroll
30 passed, test_settingOff_keepsTheGesturePath among them
Verdict: RED, as expected

## Green

Command: RevealControllerTests, AutoCollapsePopupGuardTests, AppStoreMigrationTests, LocaleCoverageTests, RevealSettingsTests, AutoCollapseRetryTests, SettingsWindowTests/test_hideOnClickElsewhereSwitch_inEveryBuild
Exit: 0
Output:
passed: 154, failed: 0
Verdict: PASS

After the repair of the review:

Command: RevealControllerTests, RevealGesturesTests, AutoCollapsePopupGuardTests
Exit: 0
Output:
passed: 99, failed: 0
Verdict: PASS

## Live (Debug builds in two VMs, real pointer clicks over VNC, the icons shown with the arrow)

macOS 27.2.1 is the native engine, macOS 26.6.2 the separator. "Holds" means the click reached the menu, button or icon and the icons stayed. Two builds: the first round had the feature without the repairs below, the second has them. The repair after the review ran in tests only.

| Click | 27, first | 27, final | 26, first | 26, final |
|---|---|---|---|---|
| Desktop | hides 5 of 5 | hides 2 of 2 | hides 5 of 5 | hides 2 of 2 |
| Another window | hides 9 of 10, see below | 10 of 10 (build with a log of each press) | hides 5 of 5 | hides 2 of 2 |
| Empty menu bar space (Accessibility allowed) | hides 5 of 5 | hides 3 of 3 | hides 5 of 5 | hides 2 of 2 |
| Icon opens its menu, click in the menu | holds 5 of 5 | holds 2 of 2 | holds 5 of 5 | holds 2 of 2 |
| Icon opens its popover, button in it | holds 5 of 5 | holds 3 of 3 | holds 4 of 5 | holds 3 of 3 |
| Popover pulled loose, button in it | hides, 1 of 1 | holds 3 of 3 | hides, 1 of 1 | holds 3 of 3 |
| Plain panel under the icon, button in it | holds 5 of 5 | holds 3 of 3 | hides 5 of 5 | holds 5 of 5 |
| Icon whose app is stopped | reads "unknown", 2 of 2 | not repeated | reads "empty", 3 of 3 | holds 5 of 5 |
| « of macOS, an icon in it, button in its popover | holds 5 of 5 | not repeated | no « there | |
| Setting off: desktop, empty bar space | | stays open 2 of 2 each | | stays open 2 of 2 each |

The row in Settings > General was seen in the running app in English and German.

## Found live and repaired here

- A popover pulled loose from the bar: a click inside it hid the icons, on 26 and 27. It no longer hangs from the bar, so the hold did not see it. Its window keeps level 25, the level of the menu bar's items, and a click there is now left alone.
- macOS 26, an icon whose app answers slowly: the click on the icon hid the icons. Accessibility then calls the icon "menu bar", which means empty space: 3 of 3 with the app of the icon stopped. The same check of the level covers it. macOS 27 answers "unknown" in that case, 2 of 2, and nothing hides.
- macOS 26, a plain panel under an icon (not a popover, level 3): Control Center owns every icon's window there, so the app of the panel is not known. A narrow window under the bar that opened after the icons were shown is now taken for such a panel.

## Not proven

- In the first round one click in a window on macOS 27 left the icons out. 15 more tries hid them each time, 10 of them with a log of each press. Cause unknown; a click that VNC lost is possible.
- Live Activity: the guest shows none. The rule of 694 is tested, not seen here.
- A second display, the camera or microphone, and presentation mode: tests or reading only.
- The App Store build did not run live. Its row and switch are tested. There a click on empty menu bar space does nothing.
- A plain panel (below level 25) that is moved away from the bar counts as another window, so a click in it hides the icons.
- An ordinary narrow window that opens right under the menu bar while the icons are shown counts as a panel, so a click in it hides nothing.
