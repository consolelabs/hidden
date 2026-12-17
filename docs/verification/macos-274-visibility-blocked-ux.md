# Verification: honest UI when macOS 27.4 blocks hiding

When macOS refuses the menu-bar visibility restriction for good (macOS 27.4 Beta 1, issue 646), Hidden Bar now latches the native engine as unavailable. Settings shows an orange card, the arrow shows a notice, later collapses answer at once and auto-collapse stops. Any other failure stays recoverable.

## Green run: the new tests

```
Command: xcodebuild test-without-building -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -only-testing:HiddenBarTests/OSBlockedVisibilityTests -only-testing:HiddenBarTests/VisibilityRefusalClassifierTests
Exit: 0
Output:
** TEST EXECUTE SUCCEEDED **
Test case 'OSBlockedVisibilityTests.testClientCoreRefusalLatchesAndAnswersWithTheDedicatedReason()' passed
Test case 'OSBlockedVisibilityTests.testLaterCollapseAndExpandNeverTouchTheServiceOrTheBar()' passed
Test case 'OSBlockedVisibilityTests.testRefusalReleasesAnythingHeld()' passed
Test case 'OSBlockedVisibilityTests.testSettingsHearsTheLatchLive()' passed
Test case 'OSBlockedVisibilityTests.testSuccessfulActivationStillCollapses()' passed
Test case 'OSBlockedVisibilityTests.testTimeoutDoesNotLatch()' passed
Test case 'OSBlockedVisibilityTests.testUnrelatedFailureDoesNotLatch()' passed
Test case 'OSBlockedVisibilityTests.testWrappedXPCServerRefusalLatchesToo()' passed
Test case 'OSBlockedVisibilityTests.testXPCServerRefusalLatchesToo()' passed
Test case 'VisibilityRefusalClassifierTests.testAnEndlessChainStopsAtTheDepthLimit()' passed
Test case 'VisibilityRefusalClassifierTests.testClientCoreRefusalMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testOtherErrorsDoNotMatch()' passed
Test case 'VisibilityRefusalClassifierTests.testRefusalNestedTwoLevelsDeepMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderAnUnderlyingErrorMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderMultipleUnderlyingErrorsMatches()' passed
Test case 'VisibilityRefusalClassifierTests.testXPCServerRefusalMatches()' passed
Verdict: PASS
```

The same change also adds tests in `HiddenTests/AutoCollapseRetryTests.swift` (auto-collapse stops after one request; a manual click shows the notice), `HiddenTests/NoHideNoticeTests.swift` (plain words, no button) and `HiddenBarTests/SettingsModelTests.swift` (card state).

## Negative control

Broken: the code comparison in `VisibilityRestrictionRefusal.matches` became `$0.code == error.code + 100`, so no real refusal matches.

```
Command: xcodebuild test-without-building ... (same two suites, with the break applied)
Exit: 65
Output:
** TEST EXECUTE FAILED **
Test case 'OSBlockedVisibilityTests.testClientCoreRefusalLatchesAndAnswersWithTheDedicatedReason()' failed
Test case 'OSBlockedVisibilityTests.testLaterCollapseAndExpandNeverTouchTheServiceOrTheBar()' failed
Test case 'OSBlockedVisibilityTests.testRefusalReleasesAnythingHeld()' failed
Test case 'OSBlockedVisibilityTests.testSettingsHearsTheLatchLive()' failed
Test case 'OSBlockedVisibilityTests.testWrappedXPCServerRefusalLatchesToo()' failed
Test case 'OSBlockedVisibilityTests.testXPCServerRefusalLatchesToo()' failed
Test case 'VisibilityRefusalClassifierTests.testClientCoreRefusalMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testRefusalNestedTwoLevelsDeepMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderAnUnderlyingErrorMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testRefusalUnderMultipleUnderlyingErrorsMatches()' failed
Test case 'VisibilityRefusalClassifierTests.testXPCServerRefusalMatches()' failed
Verdict: RED, as expected
```

The break was reverted with `git checkout`, and the green run above was taken from the restored file. The unrelated-error, timeout and success tests stay green in the red run, so the engine stays recoverable for every other failure.
