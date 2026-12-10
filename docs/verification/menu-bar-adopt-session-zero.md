# Menu bar adopt when session motion is empty

## Command

```bash
xcodebuild test -project "Hidden Bar.xcodeproj" -scheme direct \
  -destination 'platform=macOS' \
  -only-testing:HiddenTests/MenuBarLayoutResolverTests/test_adoptKeysForDrag_whenAgentCommittedBeforeSession_usesStoreBaseline \
  -only-testing:HiddenTests/MenuBarLayoutResolverTests/test_adoptKeysForDrag_storeBaseline_skipsAmbiguousSmallDrifts
```

## Exit

0

## Output

```
Test Case '-[HiddenTests.MenuBarLayoutResolverTests test_adoptKeysForDrag_whenAgentCommittedBeforeSession_usesStoreBaseline]' passed.
Test Case '-[HiddenTests.MenuBarLayoutResolverTests test_adoptKeysForDrag_storeBaseline_skipsAmbiguousSmallDrifts]' passed.
```

## Verdict

GREEN

## Negative control

```bash
bash scripts/negctl.sh \
  "xcodebuild test-without-building -project 'Hidden Bar.xcodeproj' -scheme 'Hidden Bar' -destination 'platform=macOS' -derivedDataPath \"\$HOME/.cache/hidden-bar/dd/direct\" -only-testing:HiddenTests/PinnedDragApplyTests/test_adoptKeysForDrag_whenAgentCommittedBeforeSession_usesStoreBaseline" \
  "perl -pi -e 's/best.delta >= clockSideSlotStep/best.delta >= clockSideSlotStep * 100/' hidden/Features/StatusBar/Layout/MenuBarLayout.swift"
```

Run after the fix is committed (negctl restores via git checkout).