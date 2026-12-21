//
//  LiveActivityHiderTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

#if HIDDENBAR_NATIVE_VISIBILITY

/// Contract: the plan written to Accessibility's Live Activity client list.
/// Runs in both schemes, since both define `HIDDENBAR_NATIVE_VISIBILITY`.
/// Serves: LiveActivityHider.swift (client decoding, the identity-key prefix
/// strip, and the two modes' write plans).
/// Mock boundary: `detected` and `hidden` are injected; no menu bar, pill, or
/// preference domain.
final class LiveActivityHiderTests: XCTestCase {

    private let first = "com.caldis.Mos"
    private let second = "com.henrikruscon.Klack"

    // MARK: mode storage

    // Given nothing stored, or a value the mode does not have
    // When it is decoded
    // Then both read as the default, so the pill is hidden on a fresh install
    func test_modeFallsBackToTheDefault() {
        XCTAssertEqual(LiveActivityMode(storedValue: nil), .allApps)
        XCTAssertEqual(LiveActivityMode(storedValue: 99), .allApps)
        XCTAssertEqual(LiveActivityMode(storedValue: LiveActivityMode.shown.rawValue), .shown)
    }

    // MARK: decoding

    // Given a decoded array of client ids
    // When it is read
    // Then the ids come back as they are
    func test_clientsFromDecodedArray() {
        XCTAssertEqual(LiveActivityTracker.clients(from: [first, second]), [first, second])
    }

    // Given the binary plist Accessibility stores
    // When it is read
    // Then the same ids come back, so the list survives the round trip
    func test_clientsFromBinaryPlistData() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [first, second], format: .binary, options: 0)
        XCTAssertEqual(LiveActivityTracker.clients(from: data), [first, second])
    }

    // Given a value that is neither
    // When it is read
    // Then it reads as unreadable, never as an empty list
    func test_clientsFromUnreadableValue() {
        XCTAssertNil(LiveActivityTracker.clients(from: nil))
        XCTAssertNil(LiveActivityTracker.clients(from: "not a list"))
    }

    // MARK: detected clients

    // Given a DisplayInUseState plist whose clients carry a `bundle:` prefix
    // When it is read
    // Then the ids come back bare, in order, because the setter takes the bare id
    func test_detectedClientsStripTheIdentityPrefix() throws {
        let data = try state(["bundle:\(first)", "bundle:\(second)"])
        XCTAssertEqual(LiveActivityTracker.detectedClients(from: data), [first, second])
    }

    // Given a plist holding a duplicate, an empty id, and an entry with no client
    // When it is read
    // Then the junk is dropped and the rest is deduped
    func test_detectedClientsDropsDuplicatesAndJunk() throws {
        let data = try state(["bundle:\(first)", "bundle:\(first)", "bundle:", ""])
        XCTAssertEqual(LiveActivityTracker.detectedClients(from: data), [first])
    }

    // Given a value that is not a DisplayInUseState plist
    // When it is read
    // Then it reads as unreadable
    func test_detectedClientsFromUnreadableValue() {
        XCTAssertNil(LiveActivityTracker.detectedClients(from: nil))
        XCTAssertNil(LiveActivityTracker.detectedClients(from: "not a plist"))
    }

    // MARK: plans

    // Given the clients macOS has seen
    // When hidden for all apps
    // Then every client is hidden and the plan asks for a write
    func test_planHidesEveryClient() {
        let plan = LiveActivityTracker.plan(mode: .allApps, detected: [first, second], hidden: [])
        XCTAssertEqual(plan.ids, [first, second])
        XCTAssertTrue(plan.changes)
    }

    // Given a client already hidden by another pass or an earlier version
    // When hidden for all apps
    // Then it stays hidden and nothing is rewritten, so the pill does not reappear
    func test_planKeepsAnAlreadyHiddenClient() {
        let plan = LiveActivityTracker.plan(mode: .allApps, detected: [first, second], hidden: [first, second])
        XCTAssertEqual(plan.ids.count, 2)
        XCTAssertFalse(plan.changes)
    }

    // Given clients hidden while macOS no longer lists them
    // When hidden for all apps
    // Then the hidden client is kept, so its pill does not come back
    func test_planKeepsAHiddenClientTheStateNoLongerLists() {
        let plan = LiveActivityTracker.plan(mode: .allApps, detected: [first], hidden: [first, second])
        XCTAssertTrue(plan.ids.contains(second))
        XCTAssertFalse(plan.changes)
    }

    // Given the pill shown again
    // When every client is hidden
    // Then only the clients macOS still lists are lifted, and a write is asked for
    func test_planShownLiftsTheHiddenClients() {
        let plan = LiveActivityTracker.plan(mode: .shown, detected: [first, second], hidden: [first, second])
        XCTAssertEqual(plan.ids, [first, second])
        XCTAssertTrue(plan.changes)
    }

    // Given the pill shown and nothing hidden by Hidden Bar
    // When the mode is applied
    // Then no write happens
    func test_planShownWithNothingHiddenIsANoOp() {
        let plan = LiveActivityTracker.plan(mode: .shown, detected: [first], hidden: [])
        XCTAssertTrue(plan.ids.isEmpty)
        XCTAssertFalse(plan.changes)
    }

    // Given the pill shown and a client hidden before Hidden Bar ever ran
    // When the mode is applied
    // Then only the clients macOS still lists are lifted, and that one stays hidden
    func test_planShownLeavesAClientItDidNotHide() {
        let plan = LiveActivityTracker.plan(mode: .shown, detected: [first, second], hidden: [second, "com.apple.finder"])
        XCTAssertEqual(plan.ids, [second])
        XCTAssertTrue(plan.changes)
    }

    // Given a domain that could not be read
    // When a plan is made for either mode
    // Then nothing is written, so the unreadable state is not erased
    func test_planDoesNotWriteAnUnreadableDomain() {
        XCTAssertFalse(LiveActivityTracker.plan(mode: .allApps, detected: nil, hidden: [first]).domainReadable)
        XCTAssertFalse(LiveActivityTracker.plan(mode: .shown, detected: nil, hidden: [first]).domainReadable)
        XCTAssertTrue(LiveActivityTracker.plan(mode: .shown, detected: nil, hidden: [first]).ids.isEmpty)
    }

    // MARK: helpers

    private func state(_ identityKeys: [String]) throws -> Data {
        let clients = identityKeys.map { ["client": ["identityKey": $0]] }
        return try PropertyListSerialization.data(fromPropertyList: ["clients": clients], format: .binary, options: 0)
    }
}

#endif