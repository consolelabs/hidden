//
//  ExpandCollapseActionTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import XCTest

final class ExpandCollapseActionTests: XCTestCase {

    // Assistive synthesis (VoiceOver AXPress) produces no NSEvent; a nil event
    // must still toggle the bar, matching a plain left click.
    func testNilEventToggles() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: nil, optionPressed: false), .toggle)
    }

    // A release the status item's tracking consumed is recovered without an event
    // too, and that must not demote an Option-click to a plain one: Option used to
    // collapse the whole bar there instead of revealing the always-hidden icons.
    func testNilEventKeepsOptionOnTheSeparatorToggle() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: nil, optionPressed: true), .toggleSeparators)
    }

    // A click on an expanded bar is answered on the release, and the status item
    // swallows that release: the watchdog recovers it with no event behind it.
    // Shift has to survive that recover, or the click collapses the bar instead of
    // handing it to the app.
    func testNilEventKeepsShiftOnTheFullBarSwitch() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: nil, optionPressed: false, shiftPressed: true), .toggleFullBar)
        // Option still wins, as it does on a delivered release.
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: nil, optionPressed: true, shiftPressed: true), .toggleSeparators)
    }

    func testLeftClickTogglesOnMouseDownOrUp() {
        // Controller expands on down and collapses on up; both are valid presses.
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseDown, optionPressed: false), .toggle)
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: false), .toggle)
    }

    func testRightClickShowsContextMenuOnMouseDown() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: false), .contextMenu)
    }

    func testOptionLeftTogglesSeparators() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: true), .toggleSeparators)
    }

    // Shift-click switches the app between active and inactive: it never lands on
    // the section toggle, so no icon is shown or hidden by it.
    func testShiftLeftSwitchesTheAppInsteadOfToggling() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: false, shiftPressed: true), .toggleFullBar)
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseDown, optionPressed: false, shiftPressed: true), .toggleFullBar)
    }

    func testShiftRightStillShowsContextMenu() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: false, shiftPressed: true), .contextMenu)
    }

    func testOptionWinsOverShift() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: true, shiftPressed: true), .toggleSeparators)
    }

    func testShiftDetectedFromLiveFlagsWhenEventFlagsAreEmpty() {
        XCTAssertTrue(ExpandCollapseActionResolver.isShiftPressed(eventFlags: [], liveFlags: .shift))
        XCTAssertFalse(ExpandCollapseActionResolver.isShiftPressed(eventFlags: nil, liveFlags: .option))
    }

    func testOptionRightTogglesSeparators() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: true), .toggleSeparators)
    }

    // "Right-click on the arrow": the menu unless the user picks the
    // always-hidden icons, which is what right-click did before 1.11.
    func testRightClickChoiceDefaultsToTheMenu() {
        XCTAssertEqual(RightClickAction.default, .showMenu)
        XCTAssertEqual(RightClickAction(storedValue: nil), .showMenu)
        XCTAssertEqual(RightClickAction(storedValue: "nonsense"), .showMenu)
        XCTAssertEqual(RightClickAction(storedValue: RightClickAction.showAlwaysHidden.rawValue), .showAlwaysHidden)
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: false, rightClick: .showMenu), .contextMenu)
    }

    func testRightClickShowsAlwaysHiddenIconsWhenChosen() {
        let action = ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: false, rightClick: .showAlwaysHidden)
        XCTAssertEqual(action, .toggleSeparators)
        XCTAssertFalse(action.mayShowArrivalsPrompt)
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: false, shiftPressed: true,
                                                           rightClick: .showAlwaysHidden), .toggleSeparators)
    }

    // With right-click taken, the menu stays one Option away.
    func testOptionRightClickShowsTheMenuWhenRightClickShowsAlwaysHidden() {
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: true, rightClick: .showAlwaysHidden), .contextMenu)
    }

    // The choice is about the right button only: left clicks keep their meaning.
    func testRightClickChoiceLeavesOtherPressesAlone() {
        for choice in RightClickAction.allCases {
            XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: nil, optionPressed: false, rightClick: choice), .toggle)
            XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseDown, optionPressed: false, rightClick: choice), .toggle)
            XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: false, rightClick: choice), .toggle)
            XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: true, rightClick: choice), .toggleSeparators)
            XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .leftMouseUp, optionPressed: false, shiftPressed: true, rightClick: choice),
                           .toggleFullBar)
            for type in [NSEvent.EventType.rightMouseUp, .rightMouseDragged, .leftMouseDragged] {
                XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: type, optionPressed: false, rightClick: choice), .ignore)
                XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: type, optionPressed: true, rightClick: choice), .ignore)
            }
        }
    }

    // #434: on macOS 27 the button's mouse event can arrive with no modifier
    // flags while Option is physically held; the live flags must still count.
    func testOptionDetectedFromLiveFlagsWhenEventFlagsAreEmpty() {
        XCTAssertTrue(ExpandCollapseActionResolver.isOptionPressed(eventFlags: [], liveFlags: .option))
    }

    func testOptionDetectedFromEventFlags() {
        XCTAssertTrue(ExpandCollapseActionResolver.isOptionPressed(eventFlags: .option, liveFlags: []))
    }

    func testNoOptionWhenNeitherSourceHasIt() {
        XCTAssertFalse(ExpandCollapseActionResolver.isOptionPressed(eventFlags: [], liveFlags: []))
        XCTAssertFalse(ExpandCollapseActionResolver.isOptionPressed(eventFlags: nil, liveFlags: .shift))
    }

    func testOtherMouseEventTogglesSeparators() {
        // Preserves the old else-branch: any non-left/right click lands on the
        // separators toggle.
        XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: .otherMouseDown, optionPressed: false), .toggleSeparators)
    }

    // A right-click shows the context menu and nothing else: it never lets the
    // arrivals question open, and it clears any popover hanging from the arrow.
    func testRightClickNeverOpensTheArrivalsPromptOrAnyPopover() {
        let action = ExpandCollapseActionResolver.action(eventType: .rightMouseDown, optionPressed: false)
        XCTAssertEqual(action, .contextMenu)
        XCTAssertFalse(action.mayShowArrivalsPrompt)
        XCTAssertTrue(action.closesArrowPopovers)
    }

    func testOnlyAPlainLeftClickMayShowTheArrivalsPrompt() {
        let withPrompt = ExpandCollapseAction.allCases.filter { $0.mayShowArrivalsPrompt }
        XCTAssertEqual(withPrompt, [.toggle])
        let closing = ExpandCollapseAction.allCases.filter { $0.closesArrowPopovers }
        XCTAssertEqual(closing, [.contextMenu])
    }

    // Drags and right mouse-up must not fire; left down/up are both valid presses.
    func testDragAndRightMouseUpDoNothing() {
        let leftovers: [NSEvent.EventType] = [.leftMouseDragged, .rightMouseUp, .rightMouseDragged]
        for type in leftovers {
            for option in [false, true] {
                for shift in [false, true] {
                    XCTAssertEqual(ExpandCollapseActionResolver.action(eventType: type, optionPressed: option, shiftPressed: shift),
                                   .ignore, "\(type.rawValue) option \(option) shift \(shift)")
                }
            }
        }
    }
}

// The full menu bar option must take focus: activate(ignoringOtherApps:) is
// ignored from macOS 14, so there the active state is taken from the front app (#142).
final class FullBarActivationTests: XCTestCase {

    private final class SpyApp: FullBarActivating {
        var calls: [String] = []
        func activateIgnoringOtherApps() { calls.append("ignoringOtherApps") }
        func activateFromFrontApp() { calls.append("fromFrontApp") }
    }

    func testMacOS14AndLaterTakesTheActiveStateFromTheFrontApp() {
        let app = SpyApp()
        FullBarActivation.activate(app, cooperative: true)
        XCTAssertEqual(app.calls, ["fromFrontApp"])
    }

    func testOlderMacOSKeepsTheIgnoringOtherAppsCall() {
        let app = SpyApp()
        FullBarActivation.activate(app, cooperative: false)
        XCTAssertEqual(app.calls, ["ignoringOtherApps"])
    }

    func testDefaultFollowsTheRunningOS() {
        let app = SpyApp()
        FullBarActivation.activate(app)
        XCTAssertEqual(app.calls, [FullBarActivation.usesCooperativeActivation ? "fromFrontApp" : "ignoringOtherApps"])
    }
}

final class FullBarDeactivationTests: XCTestCase {

    private typealias Screen = FullBarActivation.Screen

    // A 1920x1200 main screen and a 4K screen to its right, set higher.
    private let mainFrame = CGRect(x: 0, y: 0, width: 1920, height: 1200)
    private let sideFrame = CGRect(x: 1920, y: 430, width: 3840, height: 2160)

    private func selfHiding(_ frame: CGRect) -> Screen {
        Screen(frame: frame, visibleFrame: frame)
    }

    private func barReserved(_ frame: CGRect, height: CGFloat = 24) -> Screen {
        var visible = frame
        visible.size.height -= height
        return Screen(frame: frame, visibleFrame: visible)
    }

    private func waits(_ pointer: CGPoint, _ screens: [Screen], barHeight: CGFloat = 24) -> Bool {
        FullBarActivation.waitsBeforeDeactivating(pointer: pointer, screens: screens, barHeight: barHeight)
    }

    func testWaitsWhileThePointerIsInAMenuBarThatHidesItself() {
        XCTAssertTrue(waits(CGPoint(x: 1300, y: 1190), [selfHiding(mainFrame)]))
    }

    func testWaitsAtTheVeryTopRow() {
        XCTAssertTrue(waits(CGPoint(x: 1300, y: 1200), [selfHiding(mainFrame)]))
    }

    func testDoesNotWaitOnceThePointerLeftTheBar() {
        XCTAssertFalse(waits(CGPoint(x: 1300, y: 1100), [selfHiding(mainFrame)]))
    }

    func testDoesNotWaitWhenTheMenuBarStaysOnScreen() {
        XCTAssertFalse(waits(CGPoint(x: 1300, y: 1190), [barReserved(mainFrame)]))
    }

    func testUsesTheScreenThePointerIsOn() {
        let screens = [barReserved(mainFrame), selfHiding(sideFrame)]
        XCTAssertTrue(waits(CGPoint(x: 3000, y: sideFrame.maxY - 5), screens))
        // The main screen's bar height on the side screen is not its menu bar.
        XCTAssertFalse(waits(CGPoint(x: 3000, y: mainFrame.maxY - 5), screens))
    }

    func testATallerNotchMenuBarCountsAsTheBar() {
        XCTAssertTrue(waits(CGPoint(x: 1300, y: 1200 - 30), [selfHiding(mainFrame)], barHeight: 37))
        XCTAssertFalse(waits(CGPoint(x: 1300, y: 1200 - 30), [selfHiding(mainFrame)], barHeight: 24))
    }

    func testDoesNotWaitWithNoScreenOrNoBarHeight() {
        XCTAssertFalse(waits(CGPoint(x: 1300, y: 1190), []))
        XCTAssertFalse(waits(CGPoint(x: 1300, y: 1190), [selfHiding(mainFrame)], barHeight: 0))
    }
}

final class DoublePressDetectorTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    func testFirstPressIsSingle() {
        var detector = DoublePressDetector(interval: 0.4)
        XCTAssertFalse(detector.isDoublePress(at: start))
    }

    func testSecondPressWithinIntervalIsDouble() {
        var detector = DoublePressDetector(interval: 0.4)
        _ = detector.isDoublePress(at: start)
        XCTAssertTrue(detector.isDoublePress(at: start.addingTimeInterval(0.3)))
    }

    func testSecondPressExactlyAtIntervalIsDouble() {
        var detector = DoublePressDetector(interval: 0.4)
        _ = detector.isDoublePress(at: start)
        XCTAssertTrue(detector.isDoublePress(at: start.addingTimeInterval(0.4)))
    }

    func testSecondPressAfterIntervalStartsOver() {
        var detector = DoublePressDetector(interval: 0.4)
        _ = detector.isDoublePress(at: start)
        XCTAssertFalse(detector.isDoublePress(at: start.addingTimeInterval(0.5)))
        XCTAssertTrue(detector.isDoublePress(at: start.addingTimeInterval(0.8)))
    }

    // A triple press is a double press followed by a new single one, not two
    // overlapping doubles.
    func testThirdPressIsSingleAgain() {
        var detector = DoublePressDetector(interval: 0.4)
        _ = detector.isDoublePress(at: start)
        XCTAssertTrue(detector.isDoublePress(at: start.addingTimeInterval(0.2)))
        XCTAssertFalse(detector.isDoublePress(at: start.addingTimeInterval(0.3)))
    }
}
