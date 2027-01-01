//
//  SystemOverflowScanTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

/// Contract: on macOS 27 the floating bar lists exactly the items macOS did not
/// draw, left to right, from the frames Accessibility reports.
/// Serves: SystemOverflowScan, StatusItemCapture.
/// Mock boundary: frames measured on macOS 27.0 with 24 numbered items; no
/// Accessibility, no capture, no window.
final class SystemOverflowLayoutTests: XCTestCase {

    private struct Icon: Equatable {
        let name: String
        let item: SystemOverflowLayout.Item

        init(_ name: String, _ x: CGFloat, _ width: CGFloat, owner: pid_t = 7, y: CGFloat = 3) {
            self.name = name
            item = .init(frame: CGRect(x: x, y: y, width: width, height: 24), owner: owner)
        }
    }

    private typealias Cell = SystemOverflowLayout.Cell

    // The second display, 1920 wide from x = 1920; « ends at 2358, the clock at 3820.
    private func layout(cells: [Cell]? = nil) -> SystemOverflowLayout {
        SystemOverflowLayout(indicator: CGRect(x: 2340, y: 1, width: 18, height: 27),
                             bar: CGRect(x: 2341, y: 0, width: 1479, height: 30), cells: cells)
    }

    private func cell(_ x: CGFloat, _ width: CGFloat, owner: pid_t? = 7) -> Cell {
        Cell(frame: CGRect(x: x, y: 0, width: width, height: 30), owner: owner)
    }

    // Given the bar as measured: T9 and T10 drawn, T11 to T13 under «, T17 and T18 past the edge
    // When asking what did not fit
    // Then it is every item but the drawn ones, the newest furthest left
    func test_leftOut_isWhatMacOSStackedOrParked() {
        let icons = [Icon("T9", 2407, 55), Icon("T10", 2364, 45), Icon("T11", 2315, 43), Icon("T12", 2295, 63),
                     Icon("T13", 2313, 45), Icon("T17", 3797, 44), Icon("T18", 3778, 63)]
        XCTAssertEqual(layout().leftOut(icons, item: \.item).map(\.name), ["T18", "T17", "T13", "T12", "T11"])
        XCTAssertEqual(layout().drawn(icons, item: \.item).map(\.name), ["T9", "T10"])
    }

    // Given no « in the bar
    // When asking what did not fit
    // Then nothing: every item fits, wherever its frame says it is
    func test_withoutIndicatorEverythingFits() {
        let layout = SystemOverflowLayout(indicator: nil, bar: CGRect(x: 2341, y: 0, width: 1479, height: 30))
        XCTAssertEqual(layout.leftOut([Icon("a", 2407, 55), Icon("b", -1, 40, y: 1068)], item: \.item), [])
    }

    // Given items parked on no display, or with no size
    // When asking what did not fit
    // Then the parked one counts and the one with nothing to show does not
    func test_offDisplayCountsAndEmptyDoesNot() {
        let icons = [Icon("off", -1, 40, y: 1068), Icon("empty", 2350, 0)]
        XCTAssertEqual(layout().leftOut(icons, item: \.item).map(\.name), ["off"])
    }

    // Given an item that still reports a place among the drawn ones, over other apps' cells
    // When MenuBarAgent has no cell of its app there
    // Then it did not fit; without the cells its frame would hide it from the row
    func test_staleFrameAmongDrawnItemsDidNotFit() {
        let stale = Icon("T17", 3464, 44)
        let others = [cell(3477, 22, owner: 1), cell(3465, 42, owner: 9)]
        XCTAssertEqual(layout(cells: others).placement(of: stale.item), .parked)
        XCTAssertEqual(layout().placement(of: stale.item), .drawn)
    }

    // Given cells as measured: a little narrower than the item, or 14 points wider
    // When matching an item to its cell
    // Then both count as drawn, also where the cell does not name its app
    func test_cellMayDifferInWidth() {
        let siri = Icon("Siri", 3670, 17), chat = Icon("ChatGPT", 2898, 24), text = Icon("T1", 2748, 37)
        let layout = layout(cells: [cell(3663, 31), cell(2891, 38, owner: nil), cell(2749, 35)])
        XCTAssertEqual([siri, chat, text].map { layout.placement(of: $0.item) }, [.drawn, .drawn, .drawn])
        XCTAssertEqual(layout.cell(of: chat.item)?.frame.width, 38)
    }

    // Given a second reading in which one item grew and another stayed
    // When asking which are where they were
    // Then only the one that stayed is; without cells, any change counts
    func test_placesTellsAnItemThatMoved() {
        let grew = Icon("CPU", 3400, 40, owner: 1), stayed = Icon("T1", 3500, 40, owner: 2)
        let before = layout(cells: [cell(3398, 44, owner: 1), cell(3498, 44, owner: 2)])
        let after = layout(cells: [cell(3390, 52, owner: 1), cell(3498, 44, owner: 2)])
        XCTAssertFalse(before.places(grew.item, like: after))
        XCTAssertTrue(before.places(stayed.item, like: after))
        XCTAssertTrue(layout().places(stayed.item, like: layout()))
        XCTAssertFalse(before.places(stayed.item, like: layout()))
    }

    // Given items that were drawn before and one that never was
    // When they do not fit
    // Then the known ones keep the order they had, right of the unknown one
    func test_leftOut_keepsTheOrderItemsHadWhenDrawn() {
        let icons = [Icon("Claude", 2316, 42), Icon("Stats", 2316, 43), Icon("New", 3797, 44), Icon("Chat", 2320, 38)]
        let distance: [String: CGFloat] = ["Claude": 700, "Stats": 900, "Chat": 950]
        XCTAssertEqual(layout().leftOut(icons, item: \.item, lastDistance: { distance[$0.name] }).map(\.name),
                       ["New", "Chat", "Stats", "Claude"])
    }

    // Given a right-to-left bar: the clock at the left, « at the right end of the items
    // When placing items
    // Then the side left of « is the drawn one
    func test_rightToLeftBarIsMirrored() {
        let layout = SystemOverflowLayout(indicator: CGRect(x: 1400, y: 1, width: 18, height: 27),
                                          bar: CGRect(x: 100, y: 0, width: 1318, height: 30))
        XCTAssertEqual(layout.placement(of: Icon("drawn", 1350, 40).item), .drawn)
        XCTAssertEqual(layout.placement(of: Icon("under", 1400, 45).item), .stacked)
        XCTAssertEqual(layout.placement(of: Icon("off", 79, 44).item), .parked)
        XCTAssertLessThan(layout.distanceFromEnd(Icon("a", 200, 40).item), layout.distanceFromEnd(Icon("b", 900, 40).item))
    }

    // Given MenuBarAgent's children on 27.0 (a plain button) and on 27.2 (a named one)
    // When looking for «
    // Then each is found, and two plain buttons are not guessed between
    func test_indicatorIsFoundByNameOrAsTheOnlyPlainButton() {
        typealias Child = SystemOverflowReader.Child
        let extra = Child(role: "AXGroup", identifier: nil, frame: CGRect(x: 9, y: 0, width: 20, height: 30))
        let plain = Child(role: "AXButton", identifier: nil, frame: CGRect(x: 1, y: 0, width: 18, height: 27))
        let named = Child(role: "AXGroup", identifier: "menu-bar-overflow-indicator",
                          frame: CGRect(x: 2, y: 0, width: 18, height: 27))
        XCTAssertEqual(SystemOverflowReader.indicator(among: [extra, plain]), plain.frame)
        XCTAssertEqual(SystemOverflowReader.indicator(among: [plain, extra, named]), named.frame)
        XCTAssertNil(SystemOverflowReader.indicator(among: [plain, plain]))
        XCTAssertNil(SystemOverflowReader.indicator(among: [extra]))
    }
}

/// Contract: the row waits for the bar to stop moving, and never for ever.
final class SystemOverflowSettlerTests: XCTestCase {
    private func layout(_ x: CGFloat?) -> SystemOverflowLayout {
        SystemOverflowLayout(indicator: x.map { CGRect(x: $0, y: 1, width: 18, height: 27) },
                             bar: CGRect(x: 100, y: 0, width: 900, height: 30))
    }

    private func settler(layouts: @escaping () -> SystemOverflowLayout?, items: @escaping () -> [CGFloat],
                         slept: @escaping () -> Void = {}) -> SystemOverflowSettler<CGFloat> {
        var clock: TimeInterval = 0
        return SystemOverflowSettler<CGFloat>(
            minimumWait: 0.1, interval: 0.05, cap: 1, readLayout: layouts, readCells: { _ in nil }, readItems: items,
            item: { .init(frame: CGRect(x: $0, y: 3, width: 40, height: 24), owner: 1) },
            isSame: ==, sleep: { clock += $0; slept() }, now: { clock })
    }

    // Each call answers the next value, then the last one for good.
    private func sequence<Value>(_ values: [Value]) -> () -> Value {
        var left = values
        return { left.count > 1 ? left.removeFirst() : left[0] }
    }

    // Given a bar whose « moves, then rests, and an item that shows up one read late
    // When settling
    // Then the reading is the one two reads agree on
    func test_waitsForTwoEqualReadings() throws {
        let reading = try XCTUnwrap(settler(layouts: sequence([layout(nil), layout(300), layout(200)]),
                                            items: sequence([[90], [90, 190]])).run())
        XCTAssertEqual(reading.layout, layout(200))
        XCTAssertEqual(reading.items, [90, 190])
    }

    // Given a bar that never rests, or one that cannot be read
    // When settling
    // Then it stops at the cap, with nothing to show
    func test_givesUpAtTheCap() {
        var sleeps = 0, x: CGFloat = 0
        XCTAssertNil(settler(layouts: { x += 1; return self.layout(x) }, items: { [] }, slept: { sleeps += 1 }).run())
        XCTAssertLessThanOrEqual(sleeps, 21)
        XCTAssertNil(settler(layouts: { nil }, items: { [] }).run())
    }

    // Given items that differ on every read under a « that rests
    // When settling
    // Then the last reading is used, so the items stay in reach
    func test_restlessItemsGiveTheLastReading() {
        var count = 0
        XCTAssertNotNil(settler(layouts: { self.layout(200) }, items: { count += 1; return Array(repeating: 190, count: count) }).run())
        XCTAssertGreaterThan(count, 2)
    }
}

/// Contract: before macOS 27, no row while an app still reports where its item was parked.
final class StatusWindowSettlerTests: XCTestCase {
    // Frames measured on a MacBook Air, macOS 26.6: two items behind the notch, one drawn.
    private let leftOut = [CGRect(x: 765, y: 0, width: 38, height: 33), CGRect(x: 803, y: 0, width: 38, height: 33)]
    private let drawn = [CGRect(x: 1016, y: 0, width: 161, height: 33)]
    private let clock = CGRect(x: 1016, y: 4, width: 163, height: 24)
    private let first = CGRect(x: 764, y: 4, width: 40, height: 24)
    private let second = CGRect(x: 810, y: 4, width: 24, height: 24)
    private let parked = CGRect(x: -2111, y: 4, width: 24, height: 24)

    private func isMissing(_ items: [CGRect]) -> Bool {
        ItemWindows.isMissingItems(items, leftOut: leftOut, drawn: drawn)
    }

    private func settler(windows: @escaping () -> Int, items: @escaping () -> [CGRect],
                         slept: @escaping () -> Void = {}) -> StatusWindowSettler<Int, CGRect> {
        var clock: TimeInterval = 0
        return StatusWindowSettler<Int, CGRect>(interval: 0.05, cap: 1, readWindows: { [windows()] }, readItems: items,
            isMissingItems: { items, _ in self.isMissing(items) }, sleep: { clock += $0; slept() }, now: { clock })
    }

    // Given items that sit in their windows, and one still at its parked place
    // When asking whether the row would be short
    // Then only the parked one makes it so
    func test_itemAwayFromItsWindowIsMissing() {
        XCTAssertFalse(isMissing([first, second, clock]))
        XCTAssertTrue(isMissing([first, parked, clock]))
    }

    // Given the copies macOS 26 made of each window, left where the items were parked
    // When an item still reports that place
    // Then it is missing, until it reports its own window; the copy of a drawn window is
    // nobody's, and an item that stays parked is not waited for
    func test_copyAtTheOldPlaceDoesNotStandInForTheLateItem() {
        let copies = [CGRect(x: -2118, y: 0, width: 38, height: 33), CGRect(x: -3000, y: 0, width: 38, height: 33)]
        let drawnCopy = drawn[0].offsetBy(dx: 1, dy: 0)
        func isMissing(_ items: [CGRect]) -> Bool {
            ItemWindows.isMissingItems(items, leftOut: leftOut + [drawnCopy], drawn: drawn, parked: copies)
        }
        XCTAssertTrue(isMissing([first, parked, clock]))
        XCTAssertFalse(isMissing([first, second, clock]))
        XCTAssertFalse(isMissing([first, second, clock, CGRect(x: -2993, y: 4, width: 24, height: 24)]))
    }

    // Given a window no app reports an item for, or an item that has no window
    // When asking whether the row would be short
    // Then it is not waited for: neither will ever be paired
    func test_oneSidedLeftoversAreNotWaitedFor() {
        XCTAssertFalse(isMissing([first, clock]))
        XCTAssertFalse(isMissing([first, second, clock, parked]))
    }

    // Given an app that answers late
    // When settling
    // Then the reading has all its items
    func test_waitsForTheLateApp() throws {
        var reads = 0
        let reading = try XCTUnwrap(settler(windows: { 1 }, items: {
            reads += 1
            return reads < 4 ? [self.first, self.parked, self.clock] : [self.first, self.second, self.clock]
        }).run())
        XCTAssertEqual(reading.items, [first, second, clock])
        XCTAssertEqual(reads, 4)
    }

    // Given an app that never catches up, and a bar that never rests
    // When settling
    // Then it stops at the cap: with the items it has, and with nothing
    func test_stopsAtTheCap() {
        var sleeps = 0, moves = 0
        XCTAssertEqual(settler(windows: { 1 }, items: { [self.first, self.parked, self.clock] },
                               slept: { sleeps += 1 }).run()?.items.count, 3)
        XCTAssertLessThanOrEqual(sleeps, 21)
        XCTAssertNil(settler(windows: { moves += 1; return moves }, items: { [self.first] }).run())
    }
}

/// Contract: a picture is one item's own pixels, or nothing.
final class MenuBarPictureTests: XCTestCase {
    // A 100 x 30 point bar at 2x, at x = 1920: white 10...30, red 50...70, clear elsewhere.
    private func picture() throws -> MenuBarPicture {
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 20, y: 20, width: 40, height: 20))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 100, y: 20, width: 40, height: 20))
        return MenuBarPicture(image: try XCTUnwrap(context.makeImage()), frame: CGRect(x: 1920, y: 0, width: 100, height: 30))
    }

    private func item(_ x: CGFloat) -> CGRect { CGRect(x: 1920 + x, y: 3, width: 20, height: 24) }

    // Given a white glyph and a colored one
    // When cutting them out
    // Then each has the item's size, and only the white one takes the panel's color
    func test_iconHasTheItemsSizeAndKeepsItsColor() throws {
        let white = try XCTUnwrap(picture().icon(at: item(10)))
        XCTAssertEqual(white.nsImage.size, NSSize(width: 20, height: 24))
        XCTAssertTrue(white.nsImage.isTemplate)
        XCTAssertFalse(try XCTUnwrap(picture().icon(at: item(50))).nsImage.isTemplate)
    }

    // Given a place where the bar shows nothing, or one on another display
    // When cutting it out
    // Then there is no picture, so the app's icon stands in
    func test_nothingDrawnGivesNoPicture() throws {
        XCTAssertNil(try picture().icon(at: item(76)))
        XCTAssertNil(try picture().icon(at: CGRect(x: 10, y: 3, width: 20, height: 24)))
    }

    // Given two Spaces' bars, the first with room for one of two items only
    // When cutting both items out
    // Then both come from the bar that shows both
    func test_iconsComeFromTheBarThatShowsMost() throws {
        let whole = try picture()
        let context = try XCTUnwrap(CGContext(data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 100, y: 20, width: 40, height: 20))
        let narrow = MenuBarPicture(image: try XCTUnwrap(context.makeImage()), frame: whole.frame)
        let icons = MenuBarPicture.icons(at: [item(10), item(50)], in: [narrow, whole])
        XCTAssertEqual(icons.map { $0?.isMonochrome }, [true, false])
        XCTAssertEqual(MenuBarPicture.icons(at: [item(10)], in: []).count, 1)
    }

    // Given pictures taken on a dark bar
    // When the bar turns light, and when an app quits
    // Then only the one-color picture still stands in, and the app's pictures go
    func test_cacheDropsWhatNoLongerFits() throws {
        var cache = StatusItemPictureCache<String>()
        cache.store(try XCTUnwrap(picture().icon(at: item(10))), for: "white", pid: 1, isDark: true)
        cache.store(try XCTUnwrap(picture().icon(at: item(50))), for: "red", pid: 2, isDark: true)
        XCTAssertNotNil(cache.picture(for: "red", isDark: true))
        XCTAssertNil(cache.picture(for: "red", isDark: false))
        XCTAssertNotNil(cache.picture(for: "white", isDark: false))
        cache.keepOnly(pids: [2])
        XCTAssertNil(cache.picture(for: "white", isDark: true))
        XCTAssertNotNil(cache.picture(for: "red", isDark: true))
    }
}

/// Contract: bar changes asked for during a press run after it, in order.
final class OverflowLayoutActionQueueTests: XCTestCase {
    func test_actionsRunInOrder() {
        var queue = OverflowLayoutActionQueue()
        var expanded = true
        XCTAssertTrue(queue.enqueue { expanded = false })
        XCTAssertTrue(queue.enqueue(collapseID: 1) { expanded = true })
        XCTAssertTrue(queue.enqueue { expanded.toggle() })
        while let action = queue.popFirst() { action() }
        XCTAssertFalse(expanded)
    }

    func test_fullQueueRefusesAndTakesAgainOnceDrained() {
        var queue = OverflowLayoutActionQueue(limit: 1)
        var events: [Int] = []
        XCTAssertTrue(queue.enqueue { events.append(1) })
        XCTAssertTrue(queue.isFull)
        XCTAssertFalse(queue.enqueue { events.append(2) })
        while let action = queue.popFirst() { action() }
        XCTAssertTrue(queue.enqueue { events.append(3) })
        while let action = queue.popFirst() { action() }
        XCTAssertEqual(events, [1, 3])
    }

    func test_workAddedWhileDrainingFollowsWhatWasWaiting() {
        var queue = OverflowLayoutActionQueue()
        var events: [Int] = []
        XCTAssertTrue(queue.enqueue {
            events.append(1)
            XCTAssertTrue(queue.enqueue { events.append(3) })
        })
        XCTAssertTrue(queue.enqueue { events.append(2) })
        while let action = queue.popFirst() { action() }
        XCTAssertEqual(events, [1, 2, 3])
    }
}
