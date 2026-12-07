# Verification: adopt existing system login item status at launch (#613)

At launch, `AppDelegate.setupAutoStartApp()` now calls `AutoStart.syncAtLaunchUnlessTesting(key: UserDefaults.Key.isAutoStart)` instead of pushing `Preferences.isAutoStart` into `SMAppService`. When macOS already reports `.enabled` or `.requiresApproval` while the stored preference is still `false`, Hidden Bar adopts `true` into `UserDefaults` without calling `register()` or `unregister()`. Explicit user toggles in Settings and App Store import take-over continue to call `AutoStart.applyUnlessTesting(...)`.

## Green run: both schemes build for testing

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath /tmp/hidden-p1-613-dd/direct CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

```
Command: xcodebuild build-for-testing -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar App Store" -configuration Debug -derivedDataPath /tmp/hidden-p1-613-dd/appstore CODE_SIGNING_ALLOWED=NO
Exit: 0
Output:
** TEST BUILD SUCCEEDED **
Verdict: PASS
```

## Green run: no-host AutoStart unit tests

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath /tmp/hidden-p1-613-dd/direct CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/AutoStartTests -only-testing:HiddenBarTests/LoginItemGateTests -only-testing:HiddenBarTests/LegacyLoginItemTests -only-testing:HiddenBarTests/AutoStartTakeOverTests -only-testing:HiddenBarTests/AutoStartLaunchSyncTests
Exit: 0
Output:
** TEST SUCCEEDED **
Test case 'AutoStartLaunchSyncTests.testExplicitToggleOffAfterAdoptionCallsUnregister()' passed (0.004 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchAdoptsEnabledSystemLoginItemWithoutUnregistering()' passed (0.002 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchAdoptsRequiresApprovalSystemLoginItemWithoutUnregistering()' passed (0.002 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchDoesNotMutateServiceWhenStoredTrueAndNotRegistered()' passed (0.003 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchLeavesFalseWhenNotFoundWithoutTouchingService()' passed (0.001 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchLeavesFalseWhenNotRegisteredWithoutTouchingService()' passed (0.001 seconds)
Test case 'AutoStartLaunchSyncTests.testSyncAtLaunchUnlessTestingAdoptsWhenGateIsOpen()' passed (0.004 seconds)
Test case 'AutoStartLaunchSyncTests.testSyncAtLaunchUnlessTestingSkipsWhenGateIsClosed()' passed (0.003 seconds)
(33 additional passing test cases in LegacyLoginItemTests, AutoStartTests, AutoStartTakeOverTests, and LoginItemGateTests trimmed)
Verdict: PASS
```

## Negative control

Temporarily disabled the adoption branch in `AutoStart.syncAtLaunch` (`if false && !stored && (status == .enabled || status == .requiresApproval)`), ran `AutoStartLaunchSyncTests`, confirmed the 4 adoption tests fail RED, then restored the branch and re-ran to GREEN above.

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath /tmp/hidden-p1-613-dd/direct CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/AutoStartLaunchSyncTests
Exit: 65
Output:
** TEST FAILED **
Test case 'AutoStartLaunchSyncTests.testExplicitToggleOffAfterAdoptionCallsUnregister()' failed (0.528 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchAdoptsEnabledSystemLoginItemWithoutUnregistering()' failed (0.002 seconds)
Test case 'AutoStartLaunchSyncTests.testLaunchAdoptsRequiresApprovalSystemLoginItemWithoutUnregistering()' failed (0.002 seconds)
Test case 'AutoStartLaunchSyncTests.testSyncAtLaunchUnlessTestingAdoptsWhenGateIsOpen()' failed (0.002 seconds)
Verdict: RED, as expected
```

## Not proven

- App-hosted `HiddenTests` and full `scripts/test.sh` across both schemes are deferred to GitHub Actions `CI` (`xcode-27`) so the local desktop does not launch the host app.
- Live macOS System Settings > General > Login Items UI interaction is covered via `LoginItemServing` protocol doubles in unit tests rather than modifying the host machine's login items.
