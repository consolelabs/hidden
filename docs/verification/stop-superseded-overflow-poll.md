# Verification: stop a superseded « request from polling

`openWhenShown` waits for macOS 27's « button to appear after an expand, then opens it. It polled in a `while` loop with `Thread.sleep` on a serial queue and checked for a newer request only before the press. A replaced request therefore kept the queue until it found « or its 2 s limit ran out, and the newer request had to wait. Suggested in the review of #639.

## The fix

- Each poll is scheduled from the main queue, and only the Accessibility read runs on the serial queue, so the queue is free between polls.
- A request is checked twice per poll, both times on the main queue: before the read, so a replaced request does not read again, and after it, so the result of a read that was already under way is dropped.
- « is pressed on the first read that finds it closed. Waiting for two reads with the same frame dates from when « was clicked by position; AXPress does not use the position. A closed « whose frame cannot be read is now pressed too.
- The wait limit counts from the call, and every request reads at least once. The last poll can start up to one interval (50 ms) after the limit.
- `schedulePoll` is a new `init` parameter, `DispatchQueue.main.asyncAfter` by default, so a test can hold the polls back and run them by hand.

## The tests

The PR has two commits, so the same tests can run before and after the fix:

1. `363bca5` moves the 13 tests of opening « from `HiddenTests/SystemOverflowTests.swift` to `HiddenBarTests/SystemOverflowIndicatorTests.swift`, bodies unchanged, and adds that file and `SystemOverflowIndicator.swift` to the `HiddenBarTests` target. They drive a fake Accessibility tree and need no app. The app code is still that of `develop`.
2. `ea91d5f` is the fix, with one new test, `test_openWhenShownStopsPollingWhenANewerRequestArrives`. The 13 moved tests are not edited.

## Checks

On macOS 27.3 with Xcode 27.3. `$DD` is a temporary derived-data folder.

Before the fix, on `363bca5`, both schemes, `HiddenBarTests` only (no app host, never launches `Hidden Bar.app`):

```
Command: bash scripts/test.sh --unit-only
Exit: 0
Output (2 lines cut: a blank one and the local results path):
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    9.3     11.3     20.6     675       0  ok
Hidden Bar App Store          5.6     13.9     19.5     670       0  ok
wall clock                                     20.8
Verdict: PASS
```

After the fix, on `ea91d5f`, the same 13 and the new one:

```
Command: bash scripts/test.sh --unit-only
Exit: 0
Output (2 lines cut: a blank one and the local results path):
selection: --unit-only: HiddenBarTests (no app host)   (parallel testing: YES, schemes: both, parallel)
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    1.6     12.0     13.6     676       0  ok
Hidden Bar App Store          6.0     10.1     16.1     670       0  ok
wall clock                                     16.2
Verdict: PASS
```

The tests of opening « alone, on `ea91d5f`:

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US -parallel-testing-enabled NO -only-testing:HiddenBarTests/SystemOverflowIndicatorTests
Exit: 0
Output (the per-test lines and the result; 143 lines cut):
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_closedButtonToOpenIsNilWithoutAButton]' passed (0.001 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_closedButtonToOpenReturnsTheClosedButton]' passed (0.001 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_closedButtonToOpenSkipsAnOpenButton]' passed (0.001 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownDoesNothingWhenNoButtonAppears]' passed (0.204 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownDoesNothingWhenOpenRootIsNil]' passed (0.208 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownDoesNothingWhenShouldPressIsFalse]' passed (0.003 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownDoesNotPressAButtonThatAppearsAfterTheWaitLimit]' passed (1.206 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownDoesNotPressAnOpenButton]' passed (0.208 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownDoesNotRetryWhenPressFails]' passed (0.305 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownIgnoresAnOlderRequest]' passed (0.308 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownPressesAButtonThatAppearsWithinTheWaitLimit]' passed (0.216 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownPressesTheButtonUnderOpenRoot]' passed (0.002 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownPressesTheClosedButton]' passed (0.003 seconds).
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownStopsPollingWhenANewerRequestArrives]' passed (0.005 seconds).
** TEST SUCCEEDED **
Verdict: PASS
```

The app-hosted `HiddenTests`, with the 30 tests that stay in `SystemOverflowTests`, compile without running. Only the direct scheme holds `HiddenTests`:

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO
Exit: 0
Output (the result line; 59 lines cut):
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

### Negative controls

Run with `bash scripts/negative-control.sh` on `ea91d5f`. The local path before `HiddenBarTests/` is cut from the output.

Broke one thing: removed the check before the read. The older request reads again, so the new test counts 4 reads instead of 3.

```
Command: set -o pipefail; xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US -parallel-testing-enabled NO -only-testing:HiddenBarTests/SystemOverflowIndicatorTests 2>&1 | grep -E "error: -|Test Case .*failed \(|TEST (SUCCEEDED|FAILED)|Executed [0-9]+ tests?" | sort -u
Exit: 65
Output:
	 Executed 14 tests, with 1 failure (0 unexpected) in 3.166 (3.173) seconds
	 Executed 14 tests, with 1 failure (0 unexpected) in 3.166 (3.174) seconds
** TEST FAILED **
HiddenBarTests/SystemOverflowIndicatorTests.swift:217: error: -[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownStopsPollingWhenANewerRequestArrives] : XCTAssertEqual failed: ("4") is not equal to ("3") - the older request read again
Test Case '-[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownStopsPollingWhenANewerRequestArrives]' failed (0.511 seconds).
Verdict: RED, as expected

Broke: sed -i '' '/^        guard generation == openGeneration else { return }$/d' hidden/Features/SystemOverflow/SystemOverflowIndicator.swift (changed: hidden/Features/SystemOverflow/SystemOverflowIndicator.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
```

Broke one thing: removed the check after the read. Both requests press «. The second press fulfills the test's expectation twice, which XCTest raises as an exception, and the test process ends there. xcodebuild restarts it for the remaining tests, which is the "4 tests" line.

```
Command: set -o pipefail; xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO -testLanguage en -testRegion US -parallel-testing-enabled NO -only-testing:HiddenBarTests/SystemOverflowIndicatorTests 2>&1 | grep -E "error: -|Test Case .*failed \(|TEST (SUCCEEDED|FAILED)|Executed [0-9]+ tests?" | sort -u
Exit: 65
Output:
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.229 (0.233) seconds
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.229 (0.234) seconds
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.229 (0.235) seconds
** TEST FAILED **
HiddenBarTests/SystemOverflowIndicatorTests.swift:185: error: -[HiddenBarTests.SystemOverflowIndicatorTests test_openWhenShownIgnoresAnOlderRequest] : API violation - multiple calls made to -[XCTestExpectation fulfill] for pressed. (NSInternalInconsistencyException)
Verdict: RED, as expected

Broke: sed -i '' '/^                guard generation == self.openGeneration else { return }$/d' hidden/Features/SystemOverflow/SystemOverflowIndicator.swift (changed: hidden/Features/SystemOverflow/SystemOverflowIndicator.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
```

Repo gates, run with this file committed (`pr-shape` reads commits), with the PR's title and Bookkeeping line:

```
Command: CHECK_PR_TITLE='fix(status-bar): stop a superseded « request from polling' CHECK_PR_BODY='no-board-row: follow-up to the optional suggestion in the review of #639, no separate issue' bash scripts/check.sh
Exit: 0
Output (the result lines; 17 lines cut):
owners: 54 paths, all have a row
secret-scan: 629 tracked files, no secret found
check-no-private-data: PASS (620 tracked files, 0 leaks)
ok    title is a conventional commit subject
ok    proof: docs/verification/stop-superseded-overflow-poll.md has Exit, Output, red negative control and verdict
ok    board: no-board-row line with a reason
ok    dashes: none in added lines
pr-shape: 0 failed
check: all clear
Verdict: PASS
```

## Not proven

- `HiddenTests` was compiled but not run here (VER-01). CI on this PR runs it.
- The tests use a fake Accessibility tree, so this proof does not show the real « opening.
