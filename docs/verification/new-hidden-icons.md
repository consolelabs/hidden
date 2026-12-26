# Verification: a new app's icon is hidden once found, counted on the arrow and outlined

With Pinned sections on, "When an app adds a new icon" set to Hide It, and the menu bar set to auto-hide (macOS 27.2, direct build), an app Hidden Bar had never seen stayed shown left of the arrow after it started (Spark Desktop). While the bar is auto-hidden, the app's own `AXExtrasMenuBar` is empty, so every launch read (1 to 240 s after the start) found nothing and Hide It never applied.

Measured on 27.2 with read-only Accessibility probes:

- `com.apple.MenuBarAgent` draws every status item: ten windows (one per display and Space), each item an `AXGroup` with a frame and a remote child whose pid names the owner. Items the restriction allows are listed also while the bar is auto-hidden (63 items read with the bar hidden). One walk takes about 15 ms.
- That child's role does not tell an app's item from one of macOS's own. On 27.2.1 it is `AXButton` or `AXUnknown` in the active display's bar on screen and `AXApplication` in the others, so the owner is the first child from a process other than MenuBarAgent (see "The owner of an item" below).
- An app the restriction hides has no item anywhere, also while the bar is on screen (12 hidden apps, bar shown for 5 s: no `AXExtrasMenuBar`, none drawn by MenuBarAgent).

So a new app stays allowed until its icon is found, and is hidden then:

- The apps waited for are read together by one timer, every 2 s for a minute, then every 6 s, up to 450 s after the start. The live inventory asks MenuBarAgent and reads an app on its own only when it runs outside an Applications folder.
- `PinnedSectionResolver.resolve` takes the section for new apps; the engine passes the Settings default and reports each app it hid.
- `NewHiddenIcons` counts those apps (and the ones the arrivals inbox hid). The arrow shows the count in red, with a tooltip, until the user has seen them (an expand they asked for, or the outline shown for 0.8 s) and the bar collapses again. An app that quits or is moved to Visible stops counting.
- `NewIconsHighlighter` draws a click-through red outline over each new icon while the expanded bar shows it. Its timer runs only while there is a new icon to outline.

## Green run

Command: bash scripts/test.sh --unit-only --dd <scratch>
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    7.3      9.5     16.8     677       0  ok
Hidden Bar App Store          8.1     10.5     18.6     685       0  ok
Verdict: PASS

## Negative control

Generated with `bash scripts/negative-control.sh`, the "negative control": the launch read stops taking the Settings default and falls back to the built-in new-app section (Visible).

Command: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -derivedDataPath <scratch> -only-testing:HiddenBarTests/LaunchedAppDiscoveryTests -only-testing:HiddenBarTests/ArrivalsInboxTests CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= 2>&1 | grep -E "Executed|failed|TEST (SUCCEEDED|FAILED)" | tail -8; test ${PIPESTATUS[0]} -eq 0
Exit: 1
Output:
** TEST FAILED **
Test case 'LaunchedAppDiscoveryTests.testAppsThatStartTogetherAreReadTogether()' failed on 'My Mac - xctest (29953)' (0.187 seconds)
Test case 'LaunchedAppDiscoveryTests.testHideItHidesALaunchedAppOnceItsIconIsFound()' failed on 'My Mac - xctest (29953)' (0.006 seconds)
Verdict: RED, as expected

(Two Xcode plug-in load warnings that this Xcode install prints on every run are left out of the output.)

Broke: sed -i '' 's/table\[bundle\] = launched ? newAppSection : position/table[bundle] = launched ? PinnedSectionResolver.newAppSection : position/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift (changed: hidden/Features/StatusBar/Layout/MenuBarLayout.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).

## The owner of an item

The first version of this branch took the owner from the child whose role is `AXApplication`. In review it did not find a new app while the menu bar stayed on screen. `MenuBarAgentItems.owner(of:children:)` now compares process ids and does not read the role.

Read-only probe on a Mac with two displays and ten bar windows (27.2.1), both rules in the same run:

```
nine windows:                                old rule 6 owners, new rule 6
the active display's window, current Space:  old rule 0 owners, new rule 6   (children: AXButton x6, AXUnknown x1)
median walk of 10: old rule 9.9 ms, new rule 6.6 ms
```

The window with 0 owners moved from one display to the other when the active display changed. It stayed at 0 when the bar on the active display was auto-hidden again.

`MenuBarAgentItemsTests` runs the function on real Accessibility elements, which need no permission to make or to ask for their process. A second negative control with `bash scripts/negative-control.sh` puts the role check back:

Command: DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -derivedDataPath <scratch> -only-testing:HiddenBarTests/MenuBarAgentItemsTests CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= 2>&1 | grep -E "Executed|failed|passed|TEST (SUCCEEDED|FAILED)" | tail -8; test ${PIPESTATUS[0]} -eq 0
Exit: 1
Output:
** TEST FAILED **
Test case 'MenuBarAgentItemsTests.testAChildFromAnotherProcessNamesTheOwner()' failed on 'My Mac - xctest (30945)' (0.441 seconds)
Test case 'MenuBarAgentItemsTests.testAnItemWithOnlyMenuBarAgentsOwnChildrenHasNoOwner()' passed on 'My Mac - xctest (30945)' (0.000 seconds)
Verdict: RED, as expected

(The Xcode plug-in load warnings are left out here too.)

Broke: the `first { $0 != agent }` line of `owner(of:children:)` replaced by a loop that keeps only a child whose role is `AXApplication` (changed: hidden/Features/StatusBar/Layout/AccessibilityMenuBarInventory.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).

## Live check (macOS 27.2.1, menu bar always shown)

Build: a self-built direct copy (ad-hoc signed) that merges this branch. "Automatically hide and show the menu bar" off, two displays, several Spaces, bar collapsed, Pinned sections and Always Hidden on. The new app is a test app with one text item, run from `/Applications`, with a bundle id Hidden Bar had never seen in each run.

Hide It: hidden and counted 0.8 s after it was allowed; `pinnedSections` holds `1` (Hidden).

```
15:20:48.829 NativeVisibility: holding 107 apps (was 106); newly allowed ["org.example.hbprobe.hide"]
15:20:49.618 NewHiddenIcons: org.example.hbprobe.hide added its first icon and was hidden; 1 new
15:20:49.621 NativeVisibility: a launched app showed its status item while a restriction is held; it is hidden
15:20:49.659 NativeVisibility: holding 106 apps (was 107); newly allowed []
```

![red count on the arrow, bar always shown](new-hidden-icons/always-shown-count.png)

After a press on the arrow, the outline is drawn over the item in the bar of both displays:

![red outline over the new icon, bar always shown](new-hidden-icons/always-shown-outline.png)

After the bar collapsed by itself, the count and the tooltip are gone, and the next expand draws no outline.

Show It: listed in `pinnedSections` as `0` (Visible) 1.0 s after the start, and it stays in the bar.

```
15:22:02.896 NativeVisibility: holding 107 apps (was 106); newly allowed ["org.example.hbprobe.show"]
15:22:03.447 NativeVisibility: a launched app showed its status item while a restriction is held; it is visible
```

This run does not tell the two rules apart. The copy with the first version of this branch also hid a new app within 3 s on this Mac, because it found the item in the bar windows of the other Spaces. The next run does.

## Live check (macOS 27.2.1, one display, one Space)

The same build and test app after unplugging the second display and leaving full screen everywhere: `com.apple.MenuBarAgent` has one bar window. This is the setup of the review run.

Menu bar always shown, a new app that stays allowed (Show It), both rules polled side by side by the read-only probe:

```
1 bar window(s), 118 walks: old rule not found in 25 s; new rule found after 0.5 s
```

- Hide It: hidden and counted 2.1 s after it was allowed.
- Show It: listed in `pinnedSections` as `0` (Visible) 2.7 s after the start.
- Outline: missing for the first two apps, in a copy that had been running since before the setup was changed. After a restart of Hidden Bar it was drawn within 0.6 s of a press on the arrow. See "Not proven".

Menu bar set to auto-hide: hidden and counted within 3 s. After a click on the arrow with the pointer, the outline is drawn within about 1 s:

![red outline over the new icon, one Space, auto-hidden bar](new-hidden-icons/one-space-autohide-outline.png)

## Live check (macOS 27.2, menu bar set to auto-hide)

Build: the same feature commit on a self-built direct copy based on 1.13.4 (ad-hoc signed); this branch carries it onto `develop` without conflicts. Pinned sections on, Hide It chosen for new icons. Bandwidth+ (`au.id.haroldchu.mac.Bandwidth`), never seen by Hidden Bar before, started with the bar collapsed:

```
12:39:50.700 NativeVisibility: holding 20 apps (was 19); newly allowed ["au.id.haroldchu.mac.Bandwidth"]
12:39:52.833 NewHiddenIcons: au.id.haroldchu.mac.Bandwidth added its first icon and was hidden; 1 new
12:39:52.838 NativeVisibility: a launched app showed its status item while a restriction is held; it is hidden
12:39:52.880 NativeVisibility: holding 19 apps (was 20); newly allowed []
```

`pinnedSections` then held `1` (Hidden) for it. Screens, captured with `screencapture` and cropped to the arrow:

Collapsed, the bar revealed by the pointer. The arrow carries a red 1, and Bandwidth+ is not in the bar:

![red count on the arrow while collapsed](new-hidden-icons/collapsed-count.png)

After a click on the arrow. Bandwidth+ (the `6.9MB` reading) is drawn with the red outline, and the count stays until the bar collapses:

![red outline over the new icon after an expand](new-hidden-icons/expanded-outline.png)

The next expand after a collapse. No count, no outline:

![no count and no outline after the collapse](new-hidden-icons/after-collapse.png)

## Not proven

- Light appearance: the shots are from a dark menu bar. The count is `systemRed` with white text and the outline is red, in both appearances.
- The tooltip ("New icons hidden: %d") has no picture in a non-English locale. Its Japanese text was read from the arrow's `AXHelp` in the live run, and every locale has the string (`LocaleCoverageTests`).
- Switching "Automatically hide and show the menu bar" while Hidden Bar runs: the outline was missing or late afterwards in two of five runs of the app, and right again after a restart. It was never missing without a switch. `isBarShown` reads `NSScreen.visibleFrame`, and three of seven small test apps kept the old value of it after the same switch (made with `defaults` and the system's notification, not in System Settings). That fits, but it was not observed inside Hidden Bar itself. The count on the arrow was right each time.

## Rollback

Revert the commit. Nothing is migrated: the count lives in memory only, and the sections written are the ones Hide It already asks for.
