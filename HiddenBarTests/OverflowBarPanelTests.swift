//
//  OverflowBarPanelTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

/// Contract: the overflow bar shows the captured items on the anchor's display,
/// hands presses to the backend without claiming they worked, and closes once,
/// with the right reason.
/// Serves: OverflowBarPanel.
/// Mock boundary: the backend, displays, pointer, alert sound and notification
/// centers. Panels are built but never ordered onto the screen, and no event
/// monitor is installed, so this is safe on a live desktop.
final class OverflowBarPanelTests: XCTestCase {

    private let main = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 800, height: 600),
                                     visibleFrame: CGRect(x: 0, y: 0, width: 800, height: 570))
    private let side = PaletteScreen(frame: CGRect(x: 800, y: 0, width: 800, height: 600),
                                     visibleFrame: CGRect(x: 800, y: 0, width: 800, height: 570))
    private let thickness: CGFloat = 22

    private var anchor: CGRect?
    private var pointer = CGPoint(x: 400, y: 300)
    private var presses: [(id: String, action: OverflowBarAction)] = []
    private var answer: ((OverflowBarActivationResult) -> Void)?
    private var reasons: [OverflowBarDismissReason] = []
    private var alerts = 0
    private var startsSelected = true
    private var onAlert: (() -> Void)?
    private var app: NotificationCenter!
    private var workspace: NotificationCenter!
    private var bar: OverflowBarController!

    override func setUp() {
        super.setUp()
        anchor = CGRect(x: 400, y: 570, width: 24, height: 30)
        app = NotificationCenter()
        workspace = NotificationCenter()
        bar = makeBar()
    }

    override func tearDown() {
        bar.dismiss()
        bar = nil
        super.tearDown()
    }

    private func makeBar(timeout: TimeInterval = 60) -> OverflowBarController {
        let host = OverflowBarHost(anchorFrame: { [unowned self] in anchor },
                                   activate: { [unowned self] id, action, completion in
                                       presses.append((id, action))
                                       answer = completion
                                   },
                                   didDismiss: { [unowned self] in reasons.append($0) })
        return OverflowBarController(host: host, screens: { [main, side] in [main, side] }, pointer: { [unowned self] in pointer },
                                     notifications: app, workspaceNotifications: workspace,
                                     ordersPanelFront: false, activationTimeout: timeout,
                                     alert: { [unowned self] in alerts += 1; onAlert?() },
                                     startsSelected: { [unowned self] in startsSelected })
    }

    private func item(_ id: String, size: NSSize = NSSize(width: 30, height: 24)) throws -> OverflowBarItem {
        let image = NSImage(size: size, flipped: false) { _ in true }
        return try XCTUnwrap(OverflowBarItem(id: id, title: "Item \(id)", image: image))
    }

    private func model(_ count: Int, height: CGFloat = 24) throws -> OverflowBarModel {
        return OverflowBarModel(items: try (0..<count).map { try item("\($0)", size: NSSize(width: 30, height: height)) },
                                accessibilityLabel: "Hidden items")
    }

    private func views() throws -> [OverflowBarItemView] {
        return try XCTUnwrap(bar.contentView).itemViews
    }

    private func panelFrame() throws -> CGRect {
        return try XCTUnwrap(bar.panel).frame
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers, timestamp: 0,
                                                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    // MARK: Model

    // Given a capture that came back empty
    // When making an item
    // Then there is no item, so nothing stands in for the real picture
    func test_blankCaptureIsRefused() {
        XCTAssertNil(OverflowBarItem(id: "a", title: "A", image: NSImage(size: .zero)))
    }

    // Given an app icon standing in for an item that could not be captured
    // When showing it next to a captured one
    // Then only the stand-in is labeled as an app icon, and the shared icon keeps its size
    func test_appIconIsLabeled() throws {
        let icon = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { _ in true }
        let standIn = try XCTUnwrap(OverflowBarItem(id: "a", title: "Mail", appIcon: icon))
        XCTAssertEqual(standIn.image.size, OverflowBarItem.appIconSize)
        XCTAssertEqual(icon.size, NSSize(width: 128, height: 128))
        bar.show(OverflowBarModel(items: [standIn, try item("b")], accessibilityLabel: ""))
        let expected = String(format: "%@ (app icon)".localized, "Mail")
        XCTAssertEqual(try views().map(\.toolTip), [expected, "Item b"])
        XCTAssertEqual(try views()[0].accessibilityLabel(), expected)
        XCTAssertFalse(try XCTUnwrap(OverflowBarItem(id: "b", title: "B", image: icon)).isAppIcon)
    }

    // Given two items with one id
    // When making a model
    // Then the first one wins
    func test_repeatedIdsAreDropped() throws {
        let items = [try item("a"), try item("b"), try item("a")]
        XCTAssertEqual(OverflowBarModel(items: items, accessibilityLabel: "").items.map(\.id), ["a", "b"])
    }

    // MARK: Placement

    // Given room on both sides
    // When showing
    // Then the panel hugs its items, centred just under the anchor
    func test_centredUnderTheAnchor() throws {
        XCTAssertTrue(bar.show(try model(5)))
        let frame = try panelFrame()
        XCTAssertEqual(frame.midX, 412)
        XCTAssertEqual(frame.maxY, 570 - PalettePlacement.gapBelowMenuBar)
        XCTAssertEqual(frame.width, 5 * 30 + 4 * OverflowBarContentView.spacing + 2 * OverflowBarContentView.inset)
    }

    // Given an anchor at either end of the menu bar
    // When showing
    // Then the panel stays inside the display
    func test_clampsAtBothEdges() throws {
        anchor = CGRect(x: 2, y: 570, width: 24, height: 30)
        bar.show(try model(5))
        XCTAssertEqual(try panelFrame().minX, PalettePlacement.edgeMargin)
        anchor = CGRect(x: 770, y: 570, width: 24, height: 30)
        bar.show(try model(5))
        XCTAssertEqual(try panelFrame().maxX, 800 - PalettePlacement.edgeMargin)
    }

    // Given the pointer on another display than the anchor
    // When showing
    // Then the anchor's display wins, and the pointer's is used without an anchor
    func test_anchorDisplayBeatsPointer() throws {
        pointer = CGPoint(x: 1200, y: 300)
        bar.show(try model(5))
        XCTAssertTrue(main.visibleFrame.contains(try panelFrame()))
        anchor = nil
        bar.show(try model(5))
        XCTAssertTrue(side.visibleFrame.contains(try panelFrame()))
    }

    // Given stacked displays and an auto-hidden bar's anchor parked above the lower one
    // When choosing the display
    // Then it is the lower one, though the anchor lies inside the upper one
    func test_parkedAnchorPicksTheLowerDisplay() {
        let lower = PaletteScreen(frame: CGRect(x: 0, y: 0, width: 800, height: 600), visibleFrame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let upper = PaletteScreen(frame: CGRect(x: 0, y: 600, width: 800, height: 600), visibleFrame: CGRect(x: 0, y: 600, width: 800, height: 575))
        let parked = CGRect(x: 400, y: 600, width: 24, height: 24)
        XCTAssertEqual(OverflowBarLayout.screen(anchor: parked, pointer: CGPoint(x: 5, y: 900), in: [upper, lower],
                                                defaultThickness: thickness), lower)
    }

    // Given no display
    // When placing
    // Then there is no frame
    func test_noDisplayGivesNoFrame() {
        XCTAssertNil(OverflowBarLayout.frame(content: CGSize(width: 100, height: 36), anchor: anchor, pointer: pointer,
                                             screens: [], defaultThickness: thickness))
    }

    // Given a capture as tall as a notched menu bar
    // When showing
    // Then the row grows, so the icon keeps its size
    func test_tallCaptureKeepsItsSize() throws {
        bar.show(try model(3, height: 37))
        XCTAssertEqual(try panelFrame().height, 37 + 2 * OverflowBarContentView.inset)
        XCTAssertEqual(try views()[0].intrinsicContentSize, NSSize(width: 30, height: 37))
    }

    // MARK: Scrolling

    // Given more items than the display is wide
    // When showing, then going to the last and first item
    // Then the panel fills the width and the selected item scrolls into view
    func test_wideRowScrollsToTheSelection() throws {
        bar.show(try model(60))
        XCTAssertEqual(try panelFrame().width, 800 - 2 * PalettePlacement.edgeMargin)
        let scroll = try XCTUnwrap(bar.contentView).scrollView
        let row = try XCTUnwrap(scroll.documentView)
        XCTAssertEqual(scroll.contentView.bounds.minX, 0)
        bar.perform(.last)
        XCTAssertEqual(scroll.contentView.bounds.maxX, row.frame.width, accuracy: 1)
        bar.perform(.first)
        XCTAssertEqual(scroll.contentView.bounds.minX, 0, accuracy: 1)
    }

    // Given a plain mouse wheel
    // When it turns
    // Then the row moves sideways and stops at the end
    func test_verticalWheelScrollsSideways() throws {
        bar.show(try model(60))
        let scroll = try XCTUnwrap(bar.contentView).scrollView
        func wheel(_ lines: Int32) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0))
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }
        scroll.scrollWheel(with: try wheel(-3))
        XCTAssertGreaterThan(scroll.contentView.bounds.minX, 0)
        for _ in 0..<100 { scroll.scrollWheel(with: try wheel(-10)) }
        XCTAssertEqual(scroll.contentView.bounds.maxX, try XCTUnwrap(scroll.documentView).frame.width, accuracy: 1)
    }

    // Given a scrolled panel with a selection
    // When the items refresh
    // Then views, selection and scroll position stay
    func test_refreshKeepsPlace() throws {
        bar.show(try model(60))
        bar.perform(.last)
        let scroll = try XCTUnwrap(bar.contentView).scrollView
        let offset = scroll.contentView.bounds.minX
        let view = try views()[59]
        bar.update(try model(60))
        XCTAssertEqual(scroll.contentView.bounds.minX, offset)
        XCTAssertEqual(bar.selectedID, "59")
        XCTAssertTrue(try views()[59] === view)
    }

    // MARK: Keyboard and mouse

    func test_keysResolve() {
        let cases: [(UInt16, NSEvent.ModifierFlags, OverflowBarKey?)] = [
            (53, [], .close), (53, .command, .close), (123, [], .previous), (48, .shift, .previous),
            (124, [], .next), (48, [], .next), (115, [], .first), (119, [], .last),
            (36, [], .press), (76, [], .press), (49, [], .press), (36, .shift, .showMenu),
            (124, .capsLock, .next), (124, .command, nil), (36, .option, nil), (0, [], nil),
        ]
        for (code, modifiers, expected) in cases {
            XCTAssertEqual(OverflowBarKey.resolve(keyCode: code, modifiers: modifiers), expected, "key \(code) \(modifiers.rawValue)")
        }
    }

    // Given a panel that just opened
    // When moving past either end
    // Then the first item starts selected and the selection stops at the ends
    func test_selectionStartsFirstAndStopsAtTheEnds() throws {
        bar.show(try model(2))
        XCTAssertEqual(bar.selectedID, "0")
        XCTAssertTrue(try views()[0].isSelected)
        bar.perform(.previous)
        XCTAssertEqual(bar.selectedID, "0")
        bar.perform(.next)
        bar.perform(.next)
        XCTAssertEqual(bar.selectedID, "1")
        XCTAssertEqual(try views().map(\.isSelected), [false, true])
    }

    // Given a panel that opens while the user types in another app, without VoiceOver
    // When Return or Space arrives before any arrow key
    // Then nothing is pressed; an arrow key selects the first usable item, and then it is
    func test_typedOnKeysPressNothing() throws {
        startsSelected = false
        bar.show(try modelWithUnavailable(["0"]))
        XCTAssertNil(bar.selectedID)
        bar.perform(.press)
        bar.perform(.showMenu)
        bar.update(try modelWithUnavailable(["0"]))
        XCTAssertNil(bar.selectedID)
        XCTAssertTrue(presses.isEmpty)
        bar.perform(.next)
        XCTAssertEqual(bar.selectedID, "1")
        bar.perform(.press)
        XCTAssertEqual(presses.map(\.id), ["1"])
    }

    // Given the panel
    // When clicking, right-clicking, Control-clicking and letting go outside an item
    // Then only a release on the item presses it, with the matching action
    func test_mouseActions() throws {
        bar.show(try model(5))
        let view = try views()[3]
        let inside = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        XCTAssertTrue(try XCTUnwrap(bar.contentView).hitTest(inside) === view, "the image must not take the click")

        view.mouseDown(with: try mouse(.leftMouseDown, at: inside))
        view.mouseUp(with: try mouse(.leftMouseUp, at: NSPoint(x: -50, y: 0)))
        XCTAssertTrue(presses.isEmpty)

        view.mouseDown(with: try mouse(.leftMouseDown, at: inside))
        view.mouseUp(with: try mouse(.leftMouseUp, at: inside))
        answer?(.rejected)
        view.rightMouseDown(with: try mouse(.rightMouseDown, at: inside))
        view.rightMouseUp(with: try mouse(.rightMouseUp, at: inside))
        answer?(.rejected)
        view.mouseDown(with: try mouse(.leftMouseDown, at: inside, .control))
        view.mouseUp(with: try mouse(.leftMouseUp, at: inside, .control))
        XCTAssertEqual(presses.map(\.id), ["3", "3", "3"])
        XCTAssertEqual(presses.map(\.action), [.press, .showMenu, .showMenu])
    }

    // Given VoiceOver
    // When pressing an item
    // Then it is a named button that presses the same way
    func test_accessibility() throws {
        bar.show(try model(2))
        let view = try views()[1]
        XCTAssertEqual(view.accessibilityRole(), .button)
        XCTAssertEqual(view.accessibilityLabel(), "Item 1")
        XCTAssertEqual(try XCTUnwrap(bar.contentView).accessibilityLabel(), "Hidden items")
        XCTAssertTrue(view.accessibilityPerformPress())
        XCTAssertEqual(presses.map(\.id), ["1"])
    }

    // MARK: Activation

    // Given a press
    // When the backend has not answered
    // Then the panel stays open and takes no second press; accepted closes it
    func test_pressWaitsForTheBackend() throws {
        bar.show(try model(3))
        bar.perform(.press)
        bar.perform(.press)
        XCTAssertEqual(presses.count, 1)
        XCTAssertTrue(bar.isVisible)
        XCTAssertTrue(try views()[0].isPending)
        answer?(.accepted)
        XCTAssertFalse(bar.isVisible)
        XCTAssertEqual(reasons, [.activated])
        XCTAssertEqual(alerts, 0)
    }

    // Given a press the backend rejects
    // When it answers
    // Then the panel stays, says so, and lets the user try again
    func test_rejectionIsVisibleAndRetryable() throws {
        bar.show(try model(3))
        bar.perform(.press)
        answer?(.rejected)
        XCTAssertTrue(bar.isVisible)
        XCTAssertEqual(alerts, 1)
        XCTAssertEqual(try views().map(\.hasFailed), [true, false, false])
        XCTAssertNotEqual(try views()[0].toolTip, "Item 0")
        XCTAssertEqual(try views()[0].accessibilityHelp(), try views()[0].failureText)
        bar.perform(.press)
        XCTAssertFalse(try views()[0].hasFailed)
        XCTAssertEqual(presses.count, 2)
    }

    // Given a backend that never answers
    // When the timeout passes
    // Then the press counts as rejected and a late answer is ignored
    func test_timeoutRejects() throws {
        bar = makeBar(timeout: 0.05)
        let alerted = expectation(description: "alert")
        onAlert = { alerted.fulfill() }
        bar.show(try model(3))
        bar.perform(.press)
        wait(for: [alerted], timeout: 5)
        XCTAssertNil(bar.pendingID)
        XCTAssertTrue(try views()[0].hasFailed)
        answer?(.accepted)
        XCTAssertTrue(bar.isVisible)
    }

    // Given an answer to a press from an earlier panel
    // When a new panel is open, with a press of its own
    // Then the old answer does not touch it
    func test_staleAnswerIsIgnored() throws {
        bar.show(try model(3))
        bar.perform(.press)
        let stale = answer
        bar.show(try model(3))
        bar.perform(.press)
        stale?(.accepted)
        XCTAssertTrue(bar.isVisible)
        XCTAssertEqual(bar.pendingID, "0")
    }

    // Given a press on an item the backend then drops from the row
    // When it answers
    // Then the answer still counts
    func test_droppedItemStillGetsItsAnswer() throws {
        bar.show(try model(3))
        bar.perform(.last)
        bar.perform(.press)
        bar.update(try model(2))
        XCTAssertEqual(bar.selectedID, "0")
        answer?(.accepted)
        XCTAssertEqual(reasons, [.activated])
    }

    // MARK: Unavailable items

    private func modelWithUnavailable(_ ids: Set<String>, count: Int = 3) throws -> OverflowBarModel {
        let items = try (0..<count).map { index -> OverflowBarItem in
            var item = try item("\(index)")
            item.isAvailable = !ids.contains(item.id)
            return item
        }
        return OverflowBarModel(items: items, accessibilityLabel: "Hidden items")
    }

    // Given an item that cannot be pressed safely
    // When showing it among others
    // Then it keeps its place and size, is disabled, and says why; the others do not change
    func test_unavailableItemStaysAndSaysSo() throws {
        bar.show(try model(3))
        let frame = try panelFrame()
        bar.show(try modelWithUnavailable(["1"]))
        XCTAssertEqual(try panelFrame(), frame)
        let views = try views()
        XCTAssertEqual(views.map(\.id), ["0", "1", "2"])
        XCTAssertEqual(views.map { $0.isAccessibilityEnabled() }, [true, false, true])
        XCTAssertEqual(views[1].accessibilityLabel(), "Item 1")
        XCTAssertEqual(views[1].accessibilityHelp(), views[1].failureText)
        XCTAssertEqual(views[1].toolTip, views[1].failureText)
        XCTAssertEqual(views[0].toolTip, "Item 0")
        XCTAssertNil(views[0].accessibilityHelp())
    }

    // Given an unavailable item
    // When clicking, right-clicking, or pressing it from the keyboard
    // Then the backend is never asked, each try is heard, and the panel stays usable
    func test_unavailableItemIsNeverPressed() throws {
        bar.show(try modelWithUnavailable(["1"]))
        let view = try views()[1]
        let inside = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        view.mouseDown(with: try mouse(.leftMouseDown, at: inside))
        view.mouseUp(with: try mouse(.leftMouseUp, at: inside))
        view.rightMouseDown(with: try mouse(.rightMouseDown, at: inside))
        view.rightMouseUp(with: try mouse(.rightMouseUp, at: inside))
        XCTAssertEqual(bar.selectedID, "1")
        bar.perform(.press)
        bar.perform(.showMenu)
        XCTAssertTrue(presses.isEmpty)
        XCTAssertEqual(alerts, 4)
        XCTAssertNil(bar.pendingID)
        XCTAssertFalse(view.hasFailed)
        XCTAssertTrue(bar.isVisible)
        bar.perform(.next)
        bar.perform(.press)
        XCTAssertEqual(presses.map(\.id), ["2"])
    }

    // Given an unavailable item and an available one
    // When VoiceOver presses each or asks for its menu
    // Then the unavailable one refuses before calling anyone, and the other acts
    func test_unavailableItemRefusesAccessibilityActions() throws {
        var item = try item("a")
        for available in [false, true] {
            item.isAvailable = available
            let view = OverflowBarItemView(item: item)
            var actions: [OverflowBarAction] = []
            view.onAction = { actions.append($0) }
            XCTAssertEqual(view.accessibilityPerformPress(), available)
            XCTAssertEqual(view.accessibilityPerformShowMenu(), available)
            XCTAssertEqual(actions, available ? [.press, .showMenu] : [])
        }
    }

    // Given an app icon standing in for an item that is unavailable, or whose press failed
    // When reading its tooltip and VoiceOver text
    // Then both the app icon note and the reason are there
    func test_unavailableAppIconKeepsBothNotes() throws {
        let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { _ in true }
        var item = try XCTUnwrap(OverflowBarItem(id: "a", title: "Mail", appIcon: icon))
        let note = String(format: "%@ (app icon)".localized, "Mail")
        let reason = String(format: "%@ can't be opened from here".localized, "Mail")
        let failed = OverflowBarItemView(item: item)
        XCTAssertEqual(failed.toolTip, note)
        failed.hasFailed = true
        item.isAvailable = false
        for view in [failed, OverflowBarItemView(item: item)] {
            XCTAssertEqual(view.toolTip, note + "\n" + reason)
            XCTAssertEqual(view.accessibilityLabel(), note)
            XCTAssertEqual(view.accessibilityHelp(), reason)
        }
    }

    // Given unavailable items at the start, then only unavailable items
    // When showing
    // Then the keyboard starts on the first usable item, or on the first, and still reaches every item
    func test_selectionStartsOnAUsableItem() throws {
        bar.show(try modelWithUnavailable(["0"]))
        XCTAssertEqual(bar.selectedID, "1")
        bar.perform(.previous)
        XCTAssertEqual(bar.selectedID, "0")
        XCTAssertTrue(bar.show(try modelWithUnavailable(["0", "1", "2"])))
        XCTAssertEqual(bar.selectedID, "0")
    }

    // Given an open panel
    // When a refresh makes an item unavailable, then available again
    // Then it follows, and can be pressed again
    func test_refreshChangesAvailability() throws {
        bar.show(try model(3))
        bar.perform(.press)
        answer?(.rejected)
        bar.update(try modelWithUnavailable(["0"]))
        XCTAssertFalse(try views()[0].hasFailed)
        XCTAssertFalse(try views()[0].isAccessibilityEnabled())
        bar.perform(.press)
        XCTAssertEqual(presses.count, 1)
        bar.update(try model(3))
        XCTAssertTrue(try views()[0].isAccessibilityEnabled())
        XCTAssertEqual(try views()[0].toolTip, "Item 0")
        bar.perform(.press)
        XCTAssertEqual(presses.count, 2)
    }

    // Given a wide row that ends in an unavailable item
    // When going to the last item
    // Then it scrolls into view like any other
    func test_unavailableItemScrollsIntoView() throws {
        bar.show(try modelWithUnavailable(["59"], count: 60))
        bar.perform(.last)
        let scroll = try XCTUnwrap(bar.contentView).scrollView
        XCTAssertEqual(bar.selectedID, "59")
        XCTAssertEqual(scroll.contentView.bounds.maxX, try XCTUnwrap(scroll.documentView).frame.width, accuracy: 1)
    }

    // MARK: Dismissal

    func test_nothingToShow() throws {
        XCTAssertFalse(bar.show(try model(0)))
        XCTAssertFalse(bar.isVisible)
        XCTAssertEqual(reasons, [])
        bar.show(try model(2))
        bar.update(try model(0))
        XCTAssertEqual(reasons, [.noItems])
    }

    func test_toggle() throws {
        bar.toggle(try model(2))
        XCTAssertTrue(bar.isVisible)
        bar.toggle(try model(2))
        XCTAssertFalse(bar.isVisible)
        XCTAssertEqual(reasons, [.requested])
    }

    // Given the panel, idle or waiting for the backend
    // When Escape is typed
    // Then it closes at once
    func test_escapeAlwaysCloses() throws {
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                    context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                    isARepeat: false, keyCode: 53))
        bar.show(try model(2))
        bar.panel?.sendEvent(escape)
        bar.show(try model(2))
        bar.perform(.press)
        bar.panel?.sendEvent(escape)
        XCTAssertFalse(bar.isVisible)
        XCTAssertEqual(reasons, [.escape, .escape])
    }

    // Given the panel
    // When the mouse goes down in it, on the anchor, then elsewhere
    // Then only the last closes it; the anchor's own action does the toggling
    func test_outsideClickCloses() throws {
        bar.show(try model(2))
        bar.mouseDown(at: CGPoint(x: 100, y: 100), inPanel: true)
        bar.mouseDown(at: CGPoint(x: 410, y: 580), inPanel: false)
        XCTAssertTrue(bar.isVisible)
        bar.mouseDown(at: CGPoint(x: 100, y: 100), inPanel: false)
        XCTAssertEqual(reasons, [.outsideClick])
    }

    func test_losingKeyCloses() throws {
        bar.show(try model(2))
        bar.panel?.resignKey()
        XCTAssertEqual(reasons, [.lostFocus])
    }

    // Given a press under way
    // When opening the menu takes key, clicks and switches Space
    // Then nothing closes until the answer: accepted reports only that
    func test_focusLossWaitsForAnAcceptedPress() throws {
        bar.show(try model(2))
        bar.perform(.press)
        bar.panel?.resignKey()
        bar.mouseDown(at: CGPoint(x: 100, y: 100), inPanel: false)
        workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        XCTAssertTrue(bar.isVisible)
        XCTAssertEqual(reasons, [])
        answer?(.accepted)
        XCTAssertEqual(reasons, [.activated])
    }

    // Given a press under way that lost key
    // When the backend rejects it
    // Then the user hears it and the panel closes for the first reason
    func test_focusLossClosesAfterARejectedPress() throws {
        bar.show(try model(2))
        bar.perform(.press)
        bar.panel?.resignKey()
        bar.mouseDown(at: CGPoint(x: 100, y: 100), inPanel: false)
        answer?(.rejected)
        XCTAssertEqual(alerts, 1)
        XCTAssertEqual(reasons, [.lostFocus])
    }

    // Given the panel, even with a press under way
    // When the Mac sleeps, the session switches away or the displays change
    // Then it closes at once
    func test_systemChangesCloseAtOnce() throws {
        let changes: [(NotificationCenter, Notification.Name, OverflowBarDismissReason)] = [
            (workspace, NSWorkspace.willSleepNotification, .sleep),
            (workspace, NSWorkspace.screensDidSleepNotification, .sleep),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, .sleep),
            (app, NSApplication.didChangeScreenParametersNotification, .displaysChanged),
        ]
        for (center, name, reason) in changes {
            reasons = []
            bar.show(try model(2))
            bar.perform(.press)
            center.post(name: name, object: nil)
            XCTAssertEqual(reasons, [reason], name.rawValue)
            center.post(name: name, object: nil)
            XCTAssertEqual(reasons.count, 1, "a closed panel no longer listens to \(name.rawValue)")
        }
    }

    func test_spaceChangeCloses() throws {
        bar.show(try model(2))
        workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        XCTAssertEqual(reasons, [.spaceChanged])
    }

    // Given the panel
    // When it opens
    // Then it can take keys without making Hidden Bar the active app
    func test_panelDoesNotActivateTheApp() throws {
        bar.show(try model(2))
        let panel = try XCTUnwrap(bar.panel)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.isVisible, "tests must not put a window on the screen")
    }

    // Given a closed panel
    // When nothing else holds it
    // Then it is freed
    func test_closedPanelIsFreed() throws {
        weak var panel: OverflowBarPanel?
        try autoreleasepool {
            bar.show(try model(2))
            panel = bar.panel
            XCTAssertNotNil(panel)
            bar.dismiss()
        }
        XCTAssertNil(panel)
    }
}
