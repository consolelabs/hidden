import XCTest

#if HIDDENBAR_NATIVE_VISIBILITY

/// Contract: which « a double press opens: only a closed one under the menu bar
/// in use, at most once per request. How the buttons are found and when an item
/// counts as swallowed is in `HiddenTests/SystemOverflowTests.swift`.
/// Mock boundary: fake tree nodes stand in for live Accessibility and count
/// AXPress calls.
final class SystemOverflowIndicatorTests: XCTestCase {

    private final class FakeNode: SystemOverflowNode {
        let identifier: String?
        let frame: CGRect?
        let children: [SystemOverflowNode]
        // openWhenShown presses on the main queue; tests wait on onPress and
        // read `presses` after that wait.
        var presses = 0
        var onPress: (() -> Void)?
        // What AXPress returns: false stands for MenuBarAgent refusing it.
        let pressResult: Bool

        init(identifier: String? = nil, frame: CGRect? = nil, children: [SystemOverflowNode] = [], pressResult: Bool = true) {
            self.identifier = identifier
            self.frame = frame
            self.children = children
            self.pressResult = pressResult
        }

        func press() -> Bool {
            presses += 1
            onPress?()
            return pressResult
        }
    }

    private static let closed = "menu-bar-overflow-indicator"
    private static let open = "menu-bar-overflow-indicator-expanded"

    // Accessibility frame (top-left origin, global).
    private let mainAXFrame = CGRect(x: 640, y: 0, width: 18, height: 24)

    // MARK: opening «

    func test_closedButtonToOpenReturnsTheClosedButton() {
        let closedNode = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let openNode = FakeNode(identifier: Self.open, frame: mainAXFrame)
        let tree = FakeNode(children: [closedNode, openNode])
        XCTAssertIdentical(SystemOverflowMatcher.closedButtonToOpen(in: tree) as? FakeNode, closedNode)
    }

    func test_closedButtonToOpenSkipsAnOpenButton() {
        let openNode = FakeNode(identifier: Self.open, frame: mainAXFrame)
        let tree = FakeNode(children: [openNode])
        XCTAssertNil(SystemOverflowMatcher.closedButtonToOpen(in: tree))
    }

    func test_closedButtonToOpenIsNilWithoutAButton() {
        let tree = FakeNode(children: [FakeNode(frame: mainAXFrame)])
        XCTAssertNil(SystemOverflowMatcher.closedButtonToOpen(in: tree))
    }

    func test_openWhenShownPressesTheClosedButton() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        node.onPress = { pressed.fulfill() }
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        XCTAssertEqual(node.presses, 1)
    }

    // A refused AXPress is logged once and not retried (#589). The wait limit
    // is still running during the second wait, so a retry would land in it.
    func test_openWhenShownDoesNotRetryWhenPressFails() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame, pressResult: false)
        let pressed = expectation(description: "pressed once")
        let pressedAgain = expectation(description: "pressed again")
        pressedAgain.isInverted = true
        node.onPress = { [unowned node] in
            if node.presses == 1 { pressed.fulfill() } else { pressedAgain.fulfill() }
        }
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) }, openWaitLimit: 0.5)
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        wait(for: [pressedAgain], timeout: 0.3)
        XCTAssertEqual(node.presses, 1)
    }

    func test_openWhenShownPressesTheButtonUnderOpenRoot() {
        let targetNode = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        targetNode.onPress = { pressed.fulfill() }
        let closedNode = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        // `root` lists another Space's « first, at the same frame, as MenuBarAgent
        // does. findUnique keeps the first of the buttons that share a frame, so
        // an implementation that searched `root` instead of `openRoot` would press
        // closedNode and fail here; with targetNode first it would pass anyway.
        let indicator = SystemOverflowIndicator(root: { FakeNode(children: [closedNode, targetNode]) },
                                                openRoot: { FakeNode(children: [targetNode]) })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        XCTAssertEqual(targetNode.presses, 1)
        XCTAssertEqual(closedNode.presses, 0)
    }

    func test_openWhenShownDoesNothingWhenOpenRootIsNil() {
        let limit = 0.1
        let indicator = SystemOverflowIndicator(openRoot: { nil }, openWaitLimit: limit)
        let tried = expectation(description: "tried")
        tried.isInverted = true
        func shouldPress() -> Bool {
            tried.fulfill()
            return true
        }
        indicator.openWhenShown(if: shouldPress)
        wait(for: [tried], timeout: limit + 0.1)
    }

    // The menu bar fits: MenuBarAgent answers, but shows no «.
    func test_openWhenShownDoesNothingWhenNoButtonAppears() {
        let limit = 0.1
        let item = FakeNode(frame: mainAXFrame)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [item]) }, openWaitLimit: limit)
        let tried = expectation(description: "tried")
        tried.isInverted = true
        func shouldPress() -> Bool {
            tried.fulfill()
            return true
        }
        indicator.openWhenShown(if: shouldPress)
        wait(for: [tried], timeout: limit + 0.1)
    }

    // By the time « shows up the request has given up, so a « that a later
    // expand or the user brings up is left alone.
    func test_openWhenShownDoesNotPressAButtonThatAppearsAfterTheWaitLimit() {
        let limit = 0.2
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        pressed.isInverted = true
        node.onPress = { pressed.fulfill() }
        // The margin past the limit covers the queue starting the wait late.
        let appearsAt = Date().addingTimeInterval(limit + 0.5)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: Date() < appearsAt ? [] : [node]) },
                                                openWaitLimit: limit)
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: limit + 1)
        XCTAssertEqual(node.presses, 0)
    }

    // The same late « within the limit is pressed, so the test above fails
    // because of the limit and not because of how the fake shows «.
    func test_openWhenShownPressesAButtonThatAppearsWithinTheWaitLimit() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        node.onPress = { pressed.fulfill() }
        let appearsAt = Date().addingTimeInterval(0.2)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: Date() < appearsAt ? [] : [node]) })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        XCTAssertEqual(node.presses, 1)
    }

    func test_openWhenShownDoesNotPressAnOpenButton() {
        let limit = 0.1
        let openNode = FakeNode(identifier: Self.open, frame: mainAXFrame)
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [openNode]) }, openWaitLimit: limit)
        let tried = expectation(description: "tried")
        tried.isInverted = true
        func shouldPress() -> Bool {
            tried.fulfill()
            return true
        }
        indicator.openWhenShown(if: shouldPress)
        wait(for: [tried], timeout: limit + 0.1)
        XCTAssertEqual(openNode.presses, 0)
    }

    // Two double presses in quick succession: only the newer request presses,
    // so « is pressed once rather than opened and closed again.
    func test_openWhenShownIgnoresAnOlderRequest() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let pressed = expectation(description: "pressed")
        node.onPress = { pressed.fulfill() }
        let olderAsked = expectation(description: "older request asked")
        olderAsked.isInverted = true
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) })

        indicator.openWhenShown(if: { olderAsked.fulfill(); return true })
        indicator.openWhenShown(if: { true })
        wait(for: [pressed], timeout: 2)
        wait(for: [olderAsked], timeout: 0.3)
        XCTAssertEqual(node.presses, 1)
    }

    // Both requests read the same `openRoot`, so the reads are counted while the
    // test runs each scheduled poll by hand. `queue` is serial: a read by the older
    // request would come before the newer one's second.
    func test_openWhenShownStopsPollingWhenANewerRequestArrives() {
        var reads = 0
        var polls: [() -> Void] = []
        var scheduled = expectation(description: "older request scheduled")
        let indicator = SystemOverflowIndicator(openRoot: { reads += 1; return nil },
                                                schedulePoll: { _, poll in polls.append(poll); scheduled.fulfill() })
        indicator.openWhenShown(if: { true })
        wait(for: [scheduled], timeout: 2)
        scheduled = expectation(description: "newer request scheduled")
        indicator.openWhenShown(if: { true })
        wait(for: [scheduled], timeout: 2)
        XCTAssertEqual(reads, 2)

        scheduled = expectation(description: "newer request scheduled again")
        polls[0]()
        polls[1]()
        wait(for: [scheduled], timeout: 2)
        XCTAssertEqual(reads, 3, "the older request read again")
        XCTAssertEqual(polls.count, 3)
    }

    func test_openWhenShownDoesNothingWhenShouldPressIsFalse() {
        let node = FakeNode(identifier: Self.closed, frame: mainAXFrame)
        let asked = expectation(description: "asked")
        let indicator = SystemOverflowIndicator(openRoot: { FakeNode(children: [node]) })
        indicator.openWhenShown(if: { asked.fulfill(); return false })
        wait(for: [asked], timeout: 2)
        XCTAssertEqual(node.presses, 0)
    }
}

#endif
