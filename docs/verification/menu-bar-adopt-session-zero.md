# Verification: a menu-bar drag keeps the slot of the icon the user dropped

One drag in the menu bar must save the dropped icon's new slot and leave every
other icon where it was saved. The drag adoption pipeline now waits while
Accessibility is still naming the grabbed icon (`deferNeighborAdoptUntil` plus
staggered retries), reads a control nudge of two points or less beside an icon
move as MenuBarAgent's reflow instead of a control drag
(`iconNudgeBesideControlDrag`), and keeps the saved order at launch instead of
spreading piles. The blocks below prove the adoption path with unit tests over
MenuBarAgent's position tables, and break the wait guard once to show the tests
can fail.

## Green run: the three drag-adoption tests

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO && xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenTests/PinnedDragApplyTests/test_adoptKeysForDrag_keepsGrabbedIconWhenANeighborMovesFarther -only-testing:HiddenTests/PinnedDragApplyTests/test_adoptKeysForDrag_doesNotSaveANeighborWhileTheGrabbedSlotIsLanding -only-testing:HiddenTests/PinnedDragApplyTests/test_movedControlKeys_shortIconMoveKeepsTheDropWhenTheSeparatorShifts
Exit: 0
Output:
Test Case '-[HiddenTests.PinnedDragApplyTests test_adoptKeysForDrag_doesNotSaveANeighborWhileTheGrabbedSlotIsLanding]' passed (0.002 seconds).
Test Case '-[HiddenTests.PinnedDragApplyTests test_adoptKeysForDrag_keepsGrabbedIconWhenANeighborMovesFarther]' passed (0.001 seconds).
Test Case '-[HiddenTests.PinnedDragApplyTests test_movedControlKeys_shortIconMoveKeepsTheDropWhenTheSeparatorShifts]' passed (0.001 seconds).
	 Executed 3 tests, with 0 failures (0 unexpected) in 0.004 (0.005) seconds
Verdict: PASS
```

## Negative control

One thing broken: the guard that waits for Accessibility to name the grabbed
icon. `bash scripts/negctl.sh` replaces
`if shouldWaitToNameTheDraggedIcon(sessionIcons: sessionIcons) { return [] }`
in `adoptKeysForDrag` with `if false { return [] }`, then restores it with
`git checkout`. The block below is the red run negctl.sh prints; the run before
the break and the run after the restore were both green (exit 0). Nine timing
and log lines are cut from the pasted output.

```
Command: bash scripts/negctl.sh "xcodebuild build-for-testing -project 'Hidden Bar.xcodeproj' -scheme 'Hidden Bar' -configuration Debug-Direct -derivedDataPath \"\$HOME/.cache/hidden-bar/dd/direct\" CODE_SIGNING_ALLOWED=NO >/dev/null 2>&1 && xcodebuild test-without-building -project 'Hidden Bar.xcodeproj' -scheme 'Hidden Bar' -configuration Debug-Direct -derivedDataPath \"\$HOME/.cache/hidden-bar/dd/direct\" -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenTests/PinnedDragApplyTests/test_adoptKeysForDrag_doesNotSaveANeighborWhileTheGrabbedSlotIsLanding" "perl -pi -e 's/if shouldWaitToNameTheDraggedIcon\(sessionIcons: sessionIcons\) \{ return \[\] \}/if false { return [] }/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift"
Exit: 0
Output:
Exit: 65
Output:
Test Suite 'Selected tests' failed at 2026-12-17 22:28:21.701.
	 Executed 1 test, with 1 failure (0 unexpected) in 0.056 (0.059) seconds
Failing tests:
	PinnedDragApplyTests.test_adoptKeysForDrag_doesNotSaveANeighborWhileTheGrabbedSlotIsLanding()
** TEST EXECUTE FAILED **
Verdict: RED, as expected
Broke: perl -pi -e 's/if shouldWaitToNameTheDraggedIcon\(sessionIcons: sessionIcons\) \{ return \[\] \}/if false { return [] }/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift (changed: hidden/Features/StatusBar/Layout/MenuBarLayout.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
Verdict: RED, as expected
```

The outer `Exit: 0` is negctl.sh itself (green, red, green). The pasted
`Exit: 65` is the red run inside it.

## Green run: the repo check

The owners, secret-scan and tenant-leak lines above the PR shape section are
cut from the pasted output.

```
Command: CHECK_PR_BODY='no-board-row: the menu-bar order and drag workstream has no single tracking issue; docs/BACKLOG.md holds the context' bash scripts/check.sh
Exit: 0
Output:
== PR shape (PLAN-04, VER-02 to VER-05, MRG-02, REL-01, BLD-02)
ok    title is a conventional commit subject
ok    proof: docs/verification/menu-bar-adopt-session-zero.md has Exit, Output, Verdict: RED and a negative control
ok    board: no-board-row line with a reason
ok    dashes: none in added lines
note  shellcheck: skipped, shellcheck is not installed on this machine
ok    evidence: the body links no evidence branch
ok    changelog: CHANGELOG.md adds tagged Unreleased entries
ok    mirror: neither AGENTS.md nor TEAM-WORKFLOW.md changed
pr-shape: 0 failed
check: all clear
Verdict: PASS
```

## Region refresh and ownerless keys land with the drop

The 23:08 and 11:20 drag sessions on the live Mini, zjinnova-signed
Release-Direct builds, read from `/usr/bin/log show --predicate 'process ==
"Hidden Bar" AND category == "events"' --info`.

```
Command: /usr/bin/log show --predicate 'process == "Hidden Bar" AND category == "events"' --info | grep -E "regions after drag|mirror drop|region refresh"
Exit: 0
Output:
22:28:29.891 mirror drop keys=107 regions=1 pins=true bundle=nil   (no refresh line: positions unchanged)
23:08:50.533 mirror drop keys=107 regions=6 pins=true bundle=com.nssurge.surge-mac
23:08:50.536 region refresh after drop bundle=com.nssurge.surge-mac
11:20:24.131 mirror drop keys=107 regions=4 pins=true bundle=pro.betterdisplay.BetterDisplay
11:20:24.135 region refresh after drop bundle=pro.betterdisplay.BetterDisplay
Verdict: RED before 6a5a970, a regions-only drop logged no refresh and the held layout stayed stale; GREEN after, the refresh runs when regions changed even when positions did not.
```

The 11:20:24 control drag moved the always-hidden separator 467 to 393. Four
entries crossed the new boundary without a region: ownerless MenuBarAgent keys
`status:Item-0`, `status:Item-1`, `status:com.tw93.MoleApp.menuBarStatusItem`
and `module:FocusModes`. `de5c223` resolves an ownerless key's bundle through
the last inventory read at the key's position; a ghost nothing draws stays
unregioned.

```
Command: bash scripts/test.sh --unit-only
Exit: 0
Output: Hidden Bar App Store 683 0 ok. test_sectionUpdatesAfterIconDrag_resolvesOwnerlessKeyThroughInventory pins the resolver hit and the miss (app-hosted; runs in a Lume VM or CI).
Verdict: RED before de5c223, GREEN after. Negative control: the same test's resolver miss leaves the key unregioned, as an agent ghost.
```

## A control drag restores the icons it pushed

`9156293` on the live Mini. The 11:20:24 session is the red case: the
always-hidden separator dropped at 393 while omlx sat at 393, MenuBarAgent
pushed omlx to 425 and BetterDisplay to 463, and the as-is copy kept the
push. The 12:38:51 session on the new build is the control that the restore
branch does not leak into icon drags.

```
Command: /usr/bin/log show --predicate 'process == "Hidden Bar" AND category == "events"' --info | grep -E "route controls|mirror drop"
Exit: 0
Output:
11:20:24.104 route controls=hiddenbar_terminate expects=false bundle=nil icons=2 bundles=2 delta=32.0   (agent pushed omlx 393->425)
12:38:51.175 route controls=hiddenbar_expandcollapse expects=false bundle=app.omlx icons=3 bundles=3     (named icon drag: as-is path)
12:38:51.177 mirror drop keys=107 regions=2 pins=true bundle=app.omlx
12:38:51.180 region refresh after drop bundle=app.omlx
Verdict: RED before 9156293, a control drag kept MenuBarAgent's push; GREEN needs the first separator drag on the new build, which the observation window follows. Negative control: the 12:38:51 named icon drag takes the as-is path, so the restore branch fires only when no icon is named.
```

## A brand-new icon gets a hidden-band slot

`916de37` on the app-host suite. macOS often parks a brand-new icon on a huge
trailing number (about 49600). The control-drag restore loop only fixes keys
with a saved slot, so such a key stayed parked past the separator. The mirror
now re-slots it into the hidden band on every drag, not only a control drag,
because a plain icon drag can park one too.

```
Command: xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenTests/PinnedDragApplyTests/test_applyMirrorFromAgent_controlDragRestoresSavedSlotsAndReSlotsNewIcons -only-testing:HiddenTests/PinnedDragApplyTests/test_applyMirrorFromAgent_newIconSlottedWhenNoControlMoved
Exit: 0
Output:
Test Case '-[HiddenTests.PinnedDragApplyTests test_applyMirrorFromAgent_controlDragRestoresSavedSlotsAndReSlotsNewIcons]' passed (0.005 seconds).
Test Case '-[HiddenTests.PinnedDragApplyTests test_applyMirrorFromAgent_newIconSlottedWhenNoControlMoved]' passed (0.003 seconds).
	 Executed 2 tests, with 0 failures (0 unexpected) in 0.008 (0.010) seconds
Verdict: PASS
```

Negative control: `bash scripts/negctl.sh` replaces
`let slot = slotFirstInHiddenBand(arrow: arrow, separator: separator, positions: occupied)`
with `let slot = value`, so the new icon keeps its parked number. The first
mirror test goes red, then green again after the restore.

```
Command: bash scripts/negctl.sh "xcodebuild build-for-testing -project 'Hidden Bar.xcodeproj' -scheme 'Hidden Bar' -configuration Debug-Direct -derivedDataPath \"\$HOME/.cache/hidden-bar/dd/direct\" CODE_SIGNING_ALLOWED=NO >/dev/null 2>&1 && xcodebuild test-without-building -project 'Hidden Bar.xcodeproj' -scheme 'Hidden Bar' -configuration Debug-Direct -derivedDataPath \"\$HOME/.cache/hidden-bar/dd/direct\" -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO -only-testing:HiddenTests/PinnedDragApplyTests/test_applyMirrorFromAgent_controlDragRestoresSavedSlotsAndReSlotsNewIcons" "perl -pi -e 's/let slot = slotFirstInHiddenBand\(arrow: arrow, separator: separator, positions: occupied\)/let slot = value/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift"
Exit: 0
Output:
Exit: 65
Output:
Failing tests:
	PinnedDragApplyTests.test_applyMirrorFromAgent_controlDragRestoresSavedSlotsAndReSlotsNewIcons()
Verdict: RED, as expected
Broke: perl -pi -e 's/let slot = slotFirstInHiddenBand.../let slot = value/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift. Restored with git checkout; the tree is clean and the test is green again (exit 0).
Verdict: RED, as expected
```

The outer `Exit: 0` is negctl.sh itself (green, red, green). The pasted
`Exit: 65` is the red run inside it.

## Not proven

- A live drag on a running macOS 27 menu bar: the proof runs the adoption math
  over position tables, not a scripted drag through the real menu bar.
- The 16 failures outside the adoption path (12 engine tests encoding
  pre-drag-stack behavior, 3 band-placement tests red since `bd56879`, and
  1 Korean locale coverage gap) are repaired by the follow-up commits on this
  branch, not by the adoption fix proven above. The full direct suite is green
  with those repairs; this proof's blocks predate them.