# Verification: a copied separator leaves no memory behind on macOS 26 (#670)

macOS 26 builds a copy of each status item for another menu bar. When the copy goes away, macOS frees its window but keeps its `CAContext` and what was drawn into it. A collapsed separator is twice as wide as the widest display, so each copy left two full-width surfaces. `LegacyLengthEngine` now hides the content of a copy while it is wide, with public AppKit only, so nothing wide is drawn.

Measured in a macOS 26.6.2 (25G83) VM, 1440x900 points at 2x, Always Hidden on, bar collapsed. One round adds a virtual second display and removes it again, which makes macOS build and destroy the copies. No private method was called or replaced in Hidden Bar.

## Memory of Hidden Bar

Command: `heap`, `vmmap` and `footprint` on the running app, before and after 10 rounds
Exit: 0
Output:
```text
v1.15.0  before            | ctx=5  | full-width=0  | owned unmapped=0      | footprint=36 MB
v1.15.0  after 10 rounds   | ctx=35 | full-width=40 | owned unmapped=8976KB | footprint=60 MB
repaired before            | ctx=5  | full-width=0  | owned unmapped=0      | footprint=38 MB
repaired after 10 rounds   | ctx=35 | full-width=0  | owned unmapped=0      | footprint=49 MB
repaired after 10 more     | ctx=74 | full-width=0  | owned unmapped=0      | footprint=49 MB
repaired at rest           | ctx=74 | full-width=0  | owned unmapped=0      | footprint=42 MB
```
Verdict: PASS. The empty `CAContext` objects still leak, 3 for each round. That part is in macOS.

Between the two repaired runs of 10 rounds the arrow was clicked while a copy existed: the second menu bar hid the icons on collapse, and showed the icons and the separator line on expand.

## Unit tests

Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -testLanguage en -testRegion US CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -derivedDataPath /tmp/p670-dd -only-testing:HiddenBarTests/WideItemCopyTests -only-testing:HiddenBarTests/LegacyLengthEngineTests -only-testing:HiddenBarTests/LegacyRecoveryPatchTests
Exit: 0
Output:
```text
13 tests passed, 0 failed
** TEST SUCCEEDED **
```
Verdict: PASS

## Negative control

Mutation: the same tests against `LegacyLengthEngine.swift` without the change.

Command: the unit test command above
Exit: 65
Output:
```text
Test case 'WideItemCopyTests.testCopyWiderThanEveryDisplayIsBlankedUntilItIsNarrowAgain()' failed
** TEST FAILED **
```
Verdict: RED, as expected

## Not proven

- No real Universal Control crossing. It needs a second device.
- The App Store build was not run. It uses the same engine on macOS 26.
- macOS 27 was not measured, and the change is off there. macOS 15 and older are unchanged.
- One display size only, and no soak over days.
