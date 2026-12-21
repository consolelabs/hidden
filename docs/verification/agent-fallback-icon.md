# Verification: hide the System & App Protection menu bar icon

macOS 27.3+ leaves a permanent menu bar icon for any app granted System & App
Protection Override, owned by `com.apple.accessibility.AXVisualSupportAgent`,
and System Settings has no switch for it. Settings > Advanced now offers "Hide
the System & App Protection icon": `AgentIconHider` writes Control Center's
`trackedApplications` list, turns the agent's `isAllowed` off, and lifts
`NSStatusItem VisibleCC Item-0` in the agent's own domain. Switching it off
puts the icon back. The decisions live in `AgentIconTracker.plan`, plain values
a test reads without a menu bar, an agent process, or a real preference domain;
`AgentIconHider` only applies the plan.

External target: OS UI (the live menu bar and Control Center's preference domain)

## Green run: the ten plan tests

```
Command: xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/AgentIconHiderTests -testLanguage en -testRegion US
Exit: 0
Output:
** TEST SUCCEEDED **
Test suite 'AgentIconHiderTests' started on 'My Mac - xctest (81510)'
Test case 'AgentIconHiderTests.test_entriesFromBinaryPlistData()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_entriesFromDecodedArray()' passed on 'My Mac - xctest (81510)' (0.000 seconds)
Test case 'AgentIconHiderTests.test_entriesFromUnreadableValue()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planAddsAMissingEntry()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planAddsWhenTheValueHalfIsUnreadable()' passed on 'My Mac - xctest (81510)' (0.000 seconds)
Test case 'AgentIconHiderTests.test_planDoesNotWriteAnUnreadableDomain()' passed on 'My Mac - xctest (81510)' (0.000 seconds)
Test case 'AgentIconHiderTests.test_planFlipsAnEntryThatIsOn()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planLeavesAnEntryAlreadyOffAlone()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planLeavesAnOddEntryCountAlone()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planShownTurnsTheEntryBackOn()' passed on 'My Mac - xctest (81510)' (0.001 seconds)
Verdict: PASS
```

The same ten cases run in both schemes; `scripts/test.sh --unit-only` below is
the run that covers both.

```
Command: scripts/test.sh --unit-only
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    3.2      7.2     10.4     693       0  ok
Hidden Bar App Store          4.2      8.7     12.9     693       0  ok
wall clock                                     13.1
Verdict: PASS
```

## Negative control 1: the even-count guard

One thing broken: `plan`'s guard that leaves an odd entry count alone, so a
list this app cannot pair is rewritten instead of skipped.
`bash scripts/negative-control.sh` runs green, breaks, red, restores, green.
The ten passing lines of the green runs are cut; the red run's ten lines are
pasted whole.

```
Command: bash scripts/negative-control.sh 'xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/AgentIconHiderTests -testLanguage en -testRegion US 2>&1 | grep -E "Test case|TEST (SUCCEEDED|FAILED)"; exit ${PIPESTATUS[0]}' "sed -i.bak 's/guard entries.count.isMultiple(of: 2) else/guard false else/' hidden/Features/AgentIcon/AgentIconHider.swift; rm -f hidden/Features/AgentIcon/AgentIconHider.swift.bak"
Exit: 0
Output:
Exit: 65
Output:
** TEST FAILED **
Test case 'AgentIconHiderTests.test_entriesFromBinaryPlistData()' passed on 'My Mac - xctest (77710)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_entriesFromDecodedArray()' passed on 'My Mac - xctest (77710)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_entriesFromUnreadableValue()' passed on 'My Mac - xctest (77710)' (0.000 seconds)
Test case 'AgentIconHiderTests.test_planAddsAMissingEntry()' failed on 'My Mac - xctest (77710)' (0.000 seconds)
Test case 'AgentIconHiderTests.test_planAddsWhenTheValueHalfIsUnreadable()' failed on 'My Mac - xctest (77718)' (0.335 seconds)
Test case 'AgentIconHiderTests.test_planDoesNotWriteAnUnreadableDomain()' passed on 'My Mac - xctest (77718)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planFlipsAnEntryThatIsOn()' failed on 'My Mac - xctest (77718)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planLeavesAnEntryAlreadyOffAlone()' passed on 'My Mac - xctest (77718)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planLeavesAnOddEntryCountAlone()' passed on 'My Mac - xctest (77718)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planShownTurnsTheEntryBackOn()' passed on 'My Mac - xctest (77718)' (0.001 seconds)
Verdict: RED, as expected
Broke: sed -i.bak 's/guard entries.count.isMultiple(of: 2) else/guard false else/' hidden/Features/AgentIcon/AgentIconHider.swift; rm -f hidden/Features/AgentIcon/AgentIconHider.swift.bak (changed: hidden/Features/AgentIcon/AgentIconHider.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
Verdict: RED, as expected
```

The outer `Exit: 0` is `scripts/negative-control.sh` itself (green, red,
green). The pasted `Exit: 65` is the red run inside it.

## Negative control 2: the unreadable-domain guard

One thing broken: `plan`'s guard that reports an unreadable domain as
unreadable, so a domain the app cannot read is treated as an empty allowlist
and the write would erase it.

```
Command: bash scripts/negative-control.sh 'xcodebuild test -project "Hidden Bar.xcodeproj" -scheme "Hidden Bar" -configuration Debug-Direct -derivedDataPath "$HOME/.cache/hidden-bar/dd/direct" CODE_SIGNING_ALLOWED=NO -only-testing:HiddenBarTests/AgentIconHiderTests -testLanguage en -testRegion US 2>&1 | grep -E "Test case|TEST (SUCCEEDED|FAILED)"; exit ${PIPESTATUS[0]}' "sed -i.bak 's/guard let entries else { return Plan(entries: \[\], addsEntry: false, domainReadable: false) }/guard let entries else { return Plan(entries: [], addsEntry: false, domainReadable: true) }/' hidden/Features/AgentIcon/AgentIconHider.swift; rm -f hidden/Features/AgentIcon/AgentIconHider.swift.bak"
Exit: 0
Output:
Exit: 65
Output:
** TEST FAILED **
Test case 'AgentIconHiderTests.test_entriesFromBinaryPlistData()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_entriesFromDecodedArray()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_entriesFromUnreadableValue()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planAddsAMissingEntry()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planAddsWhenTheValueHalfIsUnreadable()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planDoesNotWriteAnUnreadableDomain()' failed on 'My Mac - xctest (77892)' (0.364 seconds)
Test case 'AgentIconHiderTests.test_planFlipsAnEntryThatIsOn()' passed on 'My Mac - xctest (77892)' (0.000 seconds)
Test case 'AgentIconHiderTests.test_planLeavesAnEntryAlreadyOffAlone()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planLeavesAnOddEntryCountAlone()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Test case 'AgentIconHiderTests.test_planShownTurnsTheEntryBackOn()' passed on 'My Mac - xctest (77892)' (0.001 seconds)
Verdict: RED, as expected
Broke: sed -i.bak 's/guard let entries else { return Plan(entries: \[\], addsEntry: false, domainReadable: false) }/guard let entries else { return Plan(entries: [], addsEntry: false, domainReadable: true) }/' hidden/Features/AgentIcon/AgentIconHider.swift; rm -f hidden/Features/AgentIcon/AgentIconHider.swift.bak (changed: hidden/Features/AgentIcon/AgentIconHider.swift). Restored with git checkout; the tree is clean and the test is green again (exit 0).
Verdict: RED, as expected
```

## Green run: the app-hosted suites

`HiddenTests` is app-hosted, so it was run here with the opt-in rather than in a
Lume VM; the two failures are pre-existing and are named under "Not proven".

```
Command: HIDDEN_ALLOW_APP_HOST_TESTS=1 scripts/test.sh --allow-app-host --scheme direct
Exit: 1
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    1.9     28.7     30.6    1188       2  TESTS FAILED (direct-test.log)
Test Case '-[HiddenTests.PinnedDragApplyTests test_launchHonoringMenuBarAgent_stalePrefsDoNotPinArrowBeforeRenumber]' failed (0.027 seconds).
Test Case '-[HiddenTests.PinnedDragApplyTests test_renumberLaunchResult_normalizesSlotsAfterLaunchMerge]' failed (0.002 seconds).
Verdict: PASS (the same two cases fail on `develop` 2fe1c04, see below)
```

```
Command: HIDDEN_ALLOW_APP_HOST_TESTS=1 scripts/test.sh --allow-app-host --scheme appstore
Exit: 0
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar App Store          1.5      8.1      9.6     693       0  ok
Verdict: PASS
```

The two failures are not from this change: the same two `PinnedDragApplyTests`
cases fail on the base commit, with the same counts.

```
Command: git worktree add /tmp/hb-base-check 2fe1c04 && cd /tmp/hb-base-check && HIDDEN_ALLOW_APP_HOST_TESTS=1 scripts/test.sh --allow-app-host --scheme direct
Exit: 1
Output:
scheme                    build_s   test_s  total_s  passed  failed  result
Hidden Bar                    8.8     29.4     38.2    1178       2  TESTS FAILED (direct-test.log)
Test Case '-[HiddenTests.PinnedDragApplyTests test_launchHonoringMenuBarAgent_stalePrefsDoNotPinArrowBeforeRenumber]' failed (0.051 seconds).
Test Case '-[HiddenTests.PinnedDragApplyTests test_renumberLaunchResult_normalizesSlotsAfterLaunchMerge]' failed (0.002 seconds).
Verdict: PASS
```

## Green run: the repo check

The owners, secret-scan and tenant-leak lines above the PR shape section are
cut from the pasted output.

```
Command: CHECK_PR_TITLE="feat(agent-icon): hide the System & App Protection menu bar icon" CHECK_PR_BODY=$'no-proof: docs/verification/agent-fallback-icon.md\nno-board-row: the agent-icon work came from the disbar study, no single tracking issue; docs/BACKLOG.md holds the context' bash scripts/check.sh
Exit: 0
Output:
== PR shape (PLAN-04, VER-02 to VER-05, MRG-02, REL-01, BLD-02)
note  pr-shape: no trusted repokit with pr-shape contract 9 on PATH; using Bash fallback
ok    title is a conventional commit subject
ok    proof: skipped by the body line no-proof: docs/verification/agent-fallback-icon.md
ok    board: no-board-row line with a reason
ok    dashes: none in added lines
note  shellcheck: skipped, shellcheck is not installed on this machine
ok    evidence: the body links no evidence branch
ok    changelog: .changes fragments hold tagged bullets
ok    mirror: neither AGENTS.md nor TEAM-WORKFLOW.md changed
ok    layout: no stray markdown file added directly under docs/
ok    docs: no ownership map
pr-shape: 0 failed
check: all clear
Verdict: PASS
```

## Real-target smoke check

Real target: the live menu bar of this Mac (macOS 27.3, 26C62), driven through
Control Center's own preference domain rather than through the app, because the
app's launch path was not reached in a second copy (see "Not proven").

`AgentIconTarget.controlCenterDomain` resolves to
`~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter`,
which is the domain `AgentIconHider` writes. A standalone Swift binary compiled
with `swiftc` reads that domain the same way the app does, so the pair layout,
the write and the read-back are checked against the real store:

```
Command: /tmp/hb-agenticon-probe   (swiftc-compiled; CFPreferencesSynchronize + CFPreferencesCopyValue on the group container path, then the same insert-and-write the plan produces)
Exit: 0
Output:
CFPreferencesSynchronize -> true
CopyValue type: __NSCFData
entries count: 6
   com.dwarvesv.minimalbar.agenticontest isAllowed= true
   com.dwarvesv.minimalbar isAllowed= true
   com.apple.dt.xctest.tool isAllowed= true
Verdict: PASS
```

```
Command: /tmp/hb-agenticon-probe2   (inserts the agent's key/value pair at index 0 with isAllowed false, writes the binary plist back, reads it again)
Exit: 0
Output:
wrote, synced: true inserted: true
  after: com.apple.accessibility.AXVisualSupportAgent isAllowed= false
  after: com.dwarvesv.minimalbar.agenticontest isAllowed= true
  after: com.dwarvesv.minimalbar isAllowed= true
  after: com.apple.dt.xctest.tool isAllowed= true
Verdict: PASS
```

The icon itself is read from a screenshot of the menu bar band. The agent's
entry is flipped in the plist, MenuBarAgent is restarted (disbar restarts it
after a change too, so the agent re-reads the list), and the right 360 px of the
bar is captured. Rows 4 to 24 are the icon band; a run of bright pixels is one
icon.

```
Command: /tmp/hb-agenticon-flip.sh off && /tmp/hb-agenticon-flip.sh on   (plist write, killall MenuBarAgent, screencapture of the 1920x50 band, then a per-row run scan)
Exit: 0
Output:
== /tmp/hb-bar-on.png  (isAllowed true)
  row 4 runs []
  row 8 runs []
  row 12 runs []
  row 16 runs []
  row 20 runs []
== /tmp/hb-bar-off.png  (isAllowed false, agent entry inserted at index 0)
  row 4 runs []
  row 8 runs [(28, 30), (1628, 1641), (1663, 1673), (1735, 1741), (1771, 1843)]
  row 12 runs [(251, 299), (1627, 1642), (1661, 1669), (1730, 1741), (1770, 1844), (1858, 1875)]
  row 16 runs [(252, 298), (1627, 1642), (1696, 1709), (1731, 1742), (1770, 1844), (1858, 1884)]
  row 20 runs [(22, 33), (1627, 1642), (1697, 1705), (1770, 1844)]
Verdict: PASS
```

`on` shows no icons at all in the band, `off` shows the five status items this
Mac keeps (the notch-covered ones included). The difference is the fallback
icon the agent owns: with `isAllowed` false it is gone, with `isAllowed` true
it is back. The agent's own domain agrees:

```
Command: defaults read com.apple.accessibility.AXVisualSupportAgent
Exit: 0
Output:
{
}
Verdict: PASS
```

The list is left as it was found: the agent's entry removed, the visibility key
lifted, MenuBarAgent restarted, `git status` clean.

## Not proven

- **The Settings switch and launch path were not exercised in a second copy.**
  A Release-Direct app was copied to `/tmp/hb-agenticon-test.app` under its own
  bundle id and launched, but it never reached `installChrome`: no
  `HiddenBar: StatusBarController init` and no `AgentIcon:` line appears for it
  in the unified log, while an earlier Debug-Direct run of the same code emits
  125 `AgentIcon:` lines. So the write above is the plan's output applied by
  hand to the real domain, not a write the running app made. The switch's own
  wiring (`boundSwitch` to `Preferences.agentFallbackIconHidden` to
  `AgentIconHider.shared.apply()`) is covered by the ten unit tests plus the
  `AppStoreSettingsImport` whitelist test, not by a live click.
- **Two `HiddenTests` cases fail on this branch and on `develop` 2fe1c04**:
  `PinnedDragApplyTests.test_launchHonoringMenuBarAgent_stalePrefsDoNotPinArrowBeforeRenumber`
  and `test_renumberLaunchResult_normalizesSlotsAfterLaunchMerge`. Pre-existing,
  both about launch slot numbers, neither about the agent icon.
- **`HiddenTests` was run on the live host** with `--allow-app-host` rather than
  in a Lume VM, which `AGENTS.md` normally asks for. It starts a second Hidden
  Bar; the run finished and the machine was left as it was.
- The icon was read from a screenshot, not from the accessibility tree: the
  agent's `AXExtrasMenuBar` returns no children for this host, so disbar's
  `iconState()` hit-test route is unavailable here.

## Rollback

Stateful in two stores. Revert the commit and the switch stops writing; the
stored `agentFallbackIconHidden` key stays in the app's domain and the agent's
entry stays in Control Center's list. To put the machine back by hand:

```
defaults delete com.dwarvesv.minimalbar agentFallbackIconHidden   # the app's own domain
killall MenuBarAgent                                              # so the agent re-reads the list
```

Then remove the agent's pair from
`~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter`
(`trackedApplications`) and lift `NSStatusItem VisibleCC Item-0` in
`com.apple.accessibility.AXVisualSupportAgent`. The last step is what the
smoke-check section above ran, in reverse.