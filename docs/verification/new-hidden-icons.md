# Verification: a new app's icon is hidden once found, counted on the arrow and outlined

With Pinned sections on, "When an app adds a new icon" set to Hide It, and the menu bar set to auto-hide (macOS 27.2, direct build), an app Hidden Bar had never seen stayed shown left of the arrow after it started (Spark Desktop). While the bar is auto-hidden, the app's own `AXExtrasMenuBar` is empty, so every launch read (1 to 240 s after the start) found nothing and Hide It never applied.

Measured on 27.2 with read-only Accessibility probes:

- `com.apple.MenuBarAgent` draws every status item: ten windows (one per display and Space), each item an `AXGroup` with a frame and a remote `AXApplication` child whose pid names the owner. Items the restriction allows are listed also while the bar is auto-hidden (63 items read with the bar hidden). One walk takes about 15 ms.
- An app the restriction hides has no item anywhere, also while the bar is on screen (12 hidden apps, bar shown for 5 s: no `AXExtrasMenuBar`, none drawn by MenuBarAgent).

So a new app stays allowed until its icon is found, and is hidden then:

- The apps waited for are read together by one timer, every 2 s for a minute, then every 6 s, up to 450 s after the start. The live inventory asks MenuBarAgent and reads an app on its own only when it runs outside an Applications folder.
- `PinnedSectionResolver.resolve` takes the section for new apps; the engine passes the Settings default and reports each app it hid.
- `NewHiddenIcons` counts those apps (and the ones the arrivals inbox hid). The arrow shows the count in red, with a tooltip, until the user has seen them (an expand they asked for, or the outline shown for 0.8 s) and the bar collapses again. An app that quits or is moved to Visible stops counting.
- `NewIconsHighlighter` draws a click-through red outline over each new icon while the expanded bar shows it.

## Green run

Command: bash scripts/test.sh --unit-only --dd <scratch>
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                   33.5     11.1     44.6     667       0  ok
Hidden Bar App Store         33.0     11.4     44.4     675       0  ok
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
- The tooltip ("New icons hidden: %d") was not captured in a non-English locale; every locale has the string (`LocaleCoverageTests`).
- Two displays: the outline is placed per bar from MenuBarAgent frames, but the live check used one display.

## Rollback

Revert the commit. Nothing is migrated: the count lives in memory only, and the sections written are the ones Hide It already asks for.
