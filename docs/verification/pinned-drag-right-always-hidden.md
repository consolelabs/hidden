# Verification: dragging an icon back right of the arrow restores Visible with Always Hidden on

With Pinned sections and the Always Hidden section both enabled on macOS 27 (direct build), `NativeVisibilityEngine.menuBarRearranged()` calls `PinnedSectionResolver.resolve` with `knowsAlwaysHidden: false` because the always-hidden separator is out of the bar while a restriction is held. When a user ⌘-dragged an icon from right of the arrow to the left, `resolve` set `pinnedSections` to `.hidden` and deleted the bundle from `observed` (`nativeVisibilityLastSections`) so a later full read finding `.alwaysHidden` would not look like a drag (#644). Dragging the same icon back right of the arrow then saw `observed[bundle] == nil`, evaluated `moved` as `false`, and left `pinnedSections` stuck at `.hidden` (#676).

`MenuBarSectionMemory` now tracks `leftOfArrow: Set<String>` (persisted by `UserDefaultsSectionMemory` under `nativeVisibilityLastLeftOfArrow`, removed when empty), and `PinnedSectionResolver.resolve` records bundles moved or launched left of the arrow under an unknown boundary there while clearing their exact `observed` entry. A later read right of the arrow (`.visible`) counts as a move and restores `pinnedSections` to `.visible`, while a full read refining an unknown left-of-arrow app to `.hidden` or `.alwaysHidden` still does not count as a drag (#593).

## Green run

Xcode is not installed on this host (Command Line Tools only, Swift 6.4.4), so the engine tests ran through `swiftc`: the `HiddenBarTests` engine sources, `HBNativeVisibilityShim.m` through `clang`, and `HiddenBarTests/MenuBarEngineTests.swift` unmodified against a local XCTest stand-in (assertions, `XCTestExpectation`, `XCTNSNotificationExpectation`, `wait(for:timeout:)`, fresh instance + `setUp()` per test). Both build flag sets were compiled and run: Direct (`-D HIDDENBAR_NATIVE_VISIBILITY -D DEBUG`) and App Store (`-D DEBUG`). CI runs `scripts/test.sh` across both Xcode schemes.

Command: <scratch>/run_engine_tests.sh --scheme direct
Exit: 0
Output:
336 ran, 0 failed, 0 skipped
Verdict: PASS

Command: <scratch>/run_engine_tests.sh --scheme appstore
Exit: 0
Output:
336 ran, 0 failed, 0 skipped
Verdict: PASS

On `develop` before this change, the same file ran 332 tests (0 failed, 0 skipped). Four tests were added in `PinnedSectionsTests` (left-then-right drag while expanded holding Always Hidden, left drag while collapsed then expand and drag right, pure resolver left-then-right + ignore-drags + full-read refinement, and launch left of arrow followed by drag right), `testUserDefaultsMemoryRoundTrips` gained `leftOfArrow` round-trip assertions, and the two existing unknown-boundary tests in `PinnedSectionsTests` now pass `observedLeftOfArrow`.

## Negative control 1: ignoring `observedLeftOfArrow` breaks dragging back right

Generated with `bash scripts/negative-control.sh` by forcing `seenLeftOfArrow` to `false` in `PinnedSectionResolver.resolve`:

Command: bash scripts/negative-control.sh "<scratch>/run_engine_tests.sh --scheme direct --filter PinnedSectionsTests" "sed -i '' 's/let seenLeftOfArrow = seen == nil && observedLeftOfArrow.contains(bundle)/let seenLeftOfArrow = false/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift"
Exit: 1
Output:
FAIL PinnedSectionsTests.testDraggingLeftThenRightWithAlwaysHiddenOnRestoresVisible
  HiddenBarTests/MenuBarEngineTests.swift:2607: XCTAssertEqual failed: (Optional(main.MenuBarSection.hidden)) is not equal to (Optional(main.MenuBarSection.visible)) -
  HiddenBarTests/MenuBarEngineTests.swift:2610: XCTAssertEqual failed: (["com.dwarvesv.minimalbar"]) is not equal to (["com.dwarvesv.minimalbar", "com.visible"]) -
FAIL PinnedSectionsTests.testDraggingLeftWhileCollapsedThenBackRightAfterExpandRestoresVisible
  HiddenBarTests/MenuBarEngineTests.swift:2632: XCTAssertEqual failed: (Optional(main.MenuBarSection.hidden)) is not equal to (Optional(main.MenuBarSection.visible)) -
  HiddenBarTests/MenuBarEngineTests.swift:2633: XCTAssertEqual failed: (["com.dwarvesv.minimalbar"]) is not equal to (["com.dwarvesv.minimalbar", "com.visible"]) -
FAIL PinnedSectionsTests.testAReadWithoutTheAlwaysHiddenBoundaryTracksLeftThenRightDrag
  HiddenBarTests/MenuBarEngineTests.swift:3045: XCTAssertEqual failed: (["app": main.MenuBarSection.hidden, "locked": main.MenuBarSection.visible]) is not equal to (["app": main.MenuBarSection.visible, "locked": main.MenuBarSection.visible]) -
FAIL PinnedSectionsTests.testALaunchReadLeftOfArrowStillCountsADragBackRight
  HiddenBarTests/MenuBarEngineTests.swift:3077: XCTAssertEqual failed: (Optional(main.MenuBarSection.hidden)) is not equal to (Optional(main.MenuBarSection.visible)) -
  HiddenBarTests/MenuBarEngineTests.swift:3078: XCTAssertEqual failed: (Optional(main.MenuBarSection.hidden)) is not equal to (Optional(main.MenuBarSection.visible)) -
35 ran, 4 failed, 0 skipped
Verdict: RED, as expected

Broke: `sed -i '' 's/let seenLeftOfArrow = seen == nil && observedLeftOfArrow.contains(bundle)/let seenLeftOfArrow = false/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift`. Restored with `git checkout`; the tree is clean and the test is green again (exit 0).

## Negative control 2: treating left-side refinement as a drag regresses #593

Generated with `bash scripts/negative-control.sh` by dropping `&& position == .visible` from `moved = seenLeftOfArrow && position == .visible`:

Command: bash scripts/negative-control.sh "<scratch>/run_engine_tests.sh --scheme direct --filter PinnedSectionsTests" "sed -i '' 's/moved = seenLeftOfArrow && position == .visible/moved = seenLeftOfArrow/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift"
Exit: 1
Output:
FAIL PinnedSectionsTests.testALaunchReadWithoutTheAlwaysHiddenBoundaryDoesNotTurnIntoADrag
  HiddenBarTests/MenuBarEngineTests.swift:3018: XCTAssertEqual failed: (Optional(main.MenuBarSection.alwaysHidden)) is not equal to (Optional(main.MenuBarSection.hidden)) -
  HiddenBarTests/MenuBarEngineTests.swift:3019: XCTAssertEqual failed: (Optional(main.MenuBarSection.alwaysHidden)) is not equal to (Optional(main.MenuBarSection.hidden)) -
FAIL PinnedSectionsTests.testAReadWithoutTheAlwaysHiddenBoundaryTracksLeftThenRightDrag
  HiddenBarTests/MenuBarEngineTests.swift:3058: XCTAssertEqual failed: (Optional(main.MenuBarSection.alwaysHidden)) is not equal to (Optional(main.MenuBarSection.hidden)) - unknown left side refining to always hidden is not a drag
35 ran, 2 failed, 0 skipped
Verdict: RED, as expected

Broke: `sed -i '' 's/moved = seenLeftOfArrow && position == .visible/moved = seenLeftOfArrow/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift`. Restored with `git checkout`; the tree is clean and the test is green again (exit 0).

## Repo checks

Command: CHECK_PR_TITLE='fix(native): restore Visible on drag right with Always Hidden on' CHECK_PR_BODY='Closes #676' bash scripts/check.sh
Exit: 0
Output:
owners: 54 paths, all have a row
secret-scan: 637 tracked files, no secret found
check-no-private-data: PASS (628 tracked files, 0 leaks)
ok    title is a conventional commit subject
ok    proof: docs/verification/pinned-drag-right-always-hidden.md has Exit, Output, red negative control and verdict
ok    board: body has a Closes #<n> line
ok    dashes: none in added lines
ok    changelog: .changes fragments hold tagged bullets
pr-shape: 0 failed
check: all clear
Verdict: PASS

## Not proven

- `scripts/test.sh --unit-only` and `xcodebuild` could not run on this machine because only Command Line Tools are installed (no Xcode.app). GitHub Actions CI runs `scripts/test.sh` on both the Direct and App Store schemes, including app-hosted `HiddenTests`.
- Live ⌘-drag on a macOS 27.2 or 27.3 desktop menu bar was not run here (this host runs macOS 27.4 where `MenuBarAgent` blocks visibility restrictions, #646). The unit tests drive `NativeVisibilityEngine` (`menuBarRearranged`, `collapse`, `expand`) and `PinnedSectionResolver` with the read sequences from #676 and #593.

## Rollback

Revert the commit. Existing `pinnedSections` and `nativeVisibilityLastSections` preference schemas are unchanged; older builds ignore `nativeVisibilityLastLeftOfArrow`, and the key is removed when empty.
