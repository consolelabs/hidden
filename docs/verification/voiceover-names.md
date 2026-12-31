# Verification: every control in Settings has a name for VoiceOver

A row of Settings gives its title to the control in it. A row of the Icons list gives the name of the app, a shortcut button says what the shortcut is for, and the four arrow styles are read as radio buttons with the chosen one on. Nothing that can be seen changes.

## Red, before the repair (the negative control)

The test was pushed before the repair. CI run 52954418875, direct build:

Command: scripts/test.sh --scheme direct
Exit: 1
Output:
Hidden Bar   build_s 63.3   test_s 68.7   passed 1077   failed 1
general: isAutoStart has no name
general: isAutoHide has no name
general: presentationShortcut and findHiddenIconShortcut are both "Set Shortcut"
menuBarApps: pinnedSections.com.test.a has no name
menuBarApps: pinnedDragLocks.com.test.b and pinnedDragLocks.com.test.a are both "Ignore drags"
Verdict: RED, as expected

These are 5 of its lines. It named 25 controls without a name, in all five tabs. One of them, the button of the status card, is hidden and empty while Hidden Bar works; the test now looks only at controls that show.

## Green

CI run 52955188986:

Command: scripts/test.sh --scheme direct; scripts/test.sh --scheme appstore
Exit: 0
Output:
Hidden Bar                   98.8     82.8    181.6    1078       0  ok
Hidden Bar App Store         65.0     37.8    102.8     707       0  ok
Verdict: PASS

## Live (macOS 27.2.1 in a VM, Debug build with this change)

The accessibility tree of the running app, read from outside with the accessibility API. A part of it:

Command: axr com.dwarvesv.minimalbar.words
Exit: 0
Output:
AXButton | title=Set Shortcut | desc=Keyboard shortcut: Set Shortcut | id=globalKey
AXButton | title=Set Shortcut | desc=Find a hidden icon: Set Shortcut | id=findHiddenIconShortcut
AXButton | title=Set Shortcut | desc=Presentation mode, Keyboard shortcut: Set Shortcut | id=presentationShortcut
AXCheckBox | title=Ignore drags | desc=Safari: Ignore drags | value=0 | id=pinnedDragLocks.com.apple.Safari
AXPopUpButton | title= | desc=Safari | value=Visible | id=pinnedSections.com.apple.Safari
AXRadioButton | title=Arrow | desc=Arrow | value=1 | id=arrowStyle.arrow
AXRadioButton | title=Chevron | desc=Chevron | value=0 | id=arrowStyle.chevron
Verdict: PASS

`axr` is a small reader made for this check; the build ran under a bundle id of its own. General, Icons and Appearance were read this way. Advanced and About were read with System Events, and every switch and popup there had its name.

## Not proven

- VoiceOver itself was not turned on: the names come from the tree it reads.
- macOS 26 and the App Store build were not looked at live.
- The app icons in the Icons list are pictures without a description, as before.
