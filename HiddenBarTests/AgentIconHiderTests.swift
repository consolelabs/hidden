//
//  AgentIconHiderTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

#if HIDDENBAR_NATIVE_VISIBILITY

/// Contract: the plan written to Control Center's menu bar list. Runs in both
/// schemes, since both define `HIDDENBAR_NATIVE_VISIBILITY`.
/// Serves: AgentIconHider.swift (the pair layout, the no-op early return, the
/// unreadable-domain guard).
/// Mock boundary: `entries` is injected; no menu bar, agent process, or domain.
final class AgentIconHiderTests: XCTestCase {

    private let target = "com.apple.accessibility.AXVisualSupportAgent"
    private let other = "com.apple.finder"

    private func key(_ bundle: String) -> Any { AgentIconTracker.Entry.key(bundle) }

    private func allowed(_ bundle: String, _ value: Bool) -> Any {
        AgentIconTracker.Entry.value(bundle, allowed: value)
    }

    private func bundle(of entry: Any) -> String? {
        AgentIconTracker.Entry.bundleIdentifier(of: entry)
    }

    private func isAllowed(of entry: Any) -> Bool? {
        (entry as? [String: Any])?["isAllowed"] as? Bool
    }

    // MARK: decoding

    // Given a decoded array
    // When it is read
    // Then the pairs come back as they are
    func test_entriesFromDecodedArray() {
        let entries: [Any] = [key(other), allowed(other, true)]
        XCTAssertEqual(AgentIconTracker.entries(from: entries)?.count, 2)
    }

    // Given the binary plist Control Center stores
    // When it is read
    // Then the same pairs come back, so the pair layout survives the round trip
    func test_entriesFromBinaryPlistData() throws {
        let entries: [Any] = [key(other), allowed(other, true), key(target), allowed(target, true)]
        let data = try PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
        let decoded = AgentIconTracker.entries(from: data)
        XCTAssertEqual(decoded?.count, 4)
        XCTAssertEqual(bundle(of: decoded?[0] as Any), other)
        XCTAssertEqual(bundle(of: decoded?[2] as Any), target)
    }

    // Given a value that is neither
    // When it is read
    // Then it reads as unreadable, never as an empty list
    func test_entriesFromUnreadableValue() {
        XCTAssertNil(AgentIconTracker.entries(from: nil))
        XCTAssertNil(AgentIconTracker.entries(from: "not a list"))
    }

    // MARK: planning

    // Given an entry already off
    // When the plan is made
    // Then the list is not rewritten, so MenuBarAgent is not woken for nothing
    func test_planLeavesAnEntryAlreadyOffAlone() {
        let entries: [Any] = [key(target), allowed(target, false)]
        let plan = AgentIconTracker.plan(entries: entries, target: target)
        XCTAssertTrue(plan.domainReadable)
        XCTAssertFalse(plan.addsEntry)
        XCTAssertEqual(isAllowed(of: plan.entries[1]), false)
        XCTAssertEqual(plan.entries as NSArray, entries as NSArray)
    }

    // Given an entry that is on
    // When the plan is made
    // Then only its `isAllowed` changes, and the pair keeps its other fields
    func test_planFlipsAnEntryThatIsOn() {
        var value = AgentIconTracker.Entry.value(target, allowed: true)
        value["dragged"] = 3
        let entries: [Any] = [key(other), allowed(other, true), key(target), value]
        let plan = AgentIconTracker.plan(entries: entries, target: target)
        XCTAssertFalse(plan.addsEntry)
        XCTAssertEqual(isAllowed(of: plan.entries[3]), false)
        XCTAssertEqual((plan.entries[3] as? [String: Any])?["dragged"] as? Int, 3)
        XCTAssertEqual(isAllowed(of: plan.entries[1]), true, "another app's entry must not change")
    }

    // Given no entry for the agent
    // When the plan is made
    // Then one is added, off, and the list keeps its other entries
    func test_planAddsAMissingEntry() {
        let entries: [Any] = [key(other), allowed(other, true)]
        let plan = AgentIconTracker.plan(entries: entries, target: target)
        XCTAssertTrue(plan.addsEntry)
        XCTAssertTrue(plan.domainReadable)
        XCTAssertEqual(plan.entries.count, 4)
        XCTAssertEqual(bundle(of: plan.entries[0]), target)
        XCTAssertEqual(isAllowed(of: plan.entries[1]), false)
        XCTAssertEqual(isAllowed(of: plan.entries[3]), true)
    }

    // Given an unreadable domain
    // When the plan is made
    // Then nothing is written, or the write would erase the list
    func test_planDoesNotWriteAnUnreadableDomain() {
        let plan = AgentIconTracker.plan(entries: nil, target: target)
        XCTAssertFalse(plan.domainReadable)
        XCTAssertTrue(plan.entries.isEmpty)
    }

    // Given an odd entry count, a format this app does not understand
    // When the plan is made
    // Then the list is left alone rather than rewritten
    func test_planLeavesAnOddEntryCountAlone() {
        let entries: [Any] = [key(other), allowed(other, true), key(target)]
        let plan = AgentIconTracker.plan(entries: entries, target: target)
        XCTAssertTrue(plan.domainReadable)
        XCTAssertFalse(plan.addsEntry)
        XCTAssertEqual(plan.entries.count, 3)
    }

    // Given an entry whose value half is not a dictionary
    // When the plan is made
    // Then a new pair is added rather than a crash on the bad one
    func test_planAddsWhenTheValueHalfIsUnreadable() {
        let entries: [Any] = [key(target), "not a dictionary"]
        let plan = AgentIconTracker.plan(entries: entries, target: target)
        XCTAssertTrue(plan.addsEntry)
        XCTAssertEqual(plan.entries.count, 4)
        XCTAssertEqual(bundle(of: plan.entries[0]), target)
    }

    // MARK: showing again

    // Given the agent's entry off
    // When the reverse plan runs
    // Then it goes back on and no other entry changes
    func test_planShownTurnsTheEntryBackOn() {
        let entries: [Any] = [key(other), allowed(other, false), key(target), allowed(target, false)]
        let updated = AgentIconTracker.planShown(entries: entries, target: target)
        XCTAssertEqual(isAllowed(of: updated[1]), false)
        XCTAssertEqual(isAllowed(of: updated[3]), true)
    }
}

#endif