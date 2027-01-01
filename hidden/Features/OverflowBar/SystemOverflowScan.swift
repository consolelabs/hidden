//
//  SystemOverflowScan.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices

// macOS 27 draws every app's status item itself, in one MenuBarAgent window per
// display. No window belongs to a single item, so which items did not fit is read
// from Accessibility frames instead of from the window list.

// MARK: - Geometry

/// The status item area of one menu bar. Frames are Accessibility frames: global,
/// top-left origin.
///
/// Measured on 27.0 with 24 items too many: macOS stacks the first ones that do
/// not fit under its own « button, their right edges on the button's, and parks
/// the rest with their right edges one point past the display's edge, or on no
/// display at all. All of them still open their menu on an Accessibility press.
struct SystemOverflowLayout: Equatable {
    /// The « button. Nil when macOS shows none: then every item fits.
    let indicator: CGRect?
    /// From « to the clock.
    let bar: CGRect
    /// Where MenuBarAgent has an item in this bar. An app can go on reporting the
    /// place its item had before the bar moved (seen on 27.0: an item that did not
    /// fit, in the middle of the ones that did); there is no cell there then.
    /// Nil when unknown: the frames alone decide.
    var cells: [Cell]?

    struct Cell: Equatable {
        let frame: CGRect
        /// The app whose item it holds, nil when MenuBarAgent does not say.
        let owner: pid_t?
    }

    /// One app's item, as that app reports it.
    struct Item: Equatable {
        let frame: CGRect
        let owner: pid_t
    }

    enum Placement: Equatable {
        case drawn
        /// Under «: the next items to appear when there is room.
        case stacked
        /// Off the bar: further left than the stacked ones.
        case parked
    }

    // Frames are whole points, and the items that fit start right at the button's edge.
    static let slack: CGFloat = 4
    // A cell and its item share their centre. The cell is up to 2 points narrower
    // or 14 wider (27.0), which leaves out a neighbour's.
    static let cellWidthDifference: ClosedRange<CGFloat> = -6...18

    func placement(of item: Item) -> Placement {
        let frame = item.frame
        guard let indicator else { return .drawn }
        guard frame.midY >= bar.minY, frame.midY <= bar.maxY else { return .parked }
        // « sits at the inner end of the items, so the side it is on gives the
        // direction of the bar, right-to-left languages included.
        let drawn = indicator.midX <= bar.midX
            ? (indicator.maxX - Self.slack)...max(bar.maxX + Self.slack, indicator.maxX)
            : min(bar.minX - Self.slack, indicator.minX)...(indicator.minX + Self.slack)
        if drawn.contains(frame.minX) && drawn.contains(frame.maxX) { return cells == nil || cell(of: item) != nil ? .drawn : .parked }
        let reach = indicator.insetBy(dx: -Self.slack, dy: -Self.slack)
        return reach.minX < frame.maxX && frame.minX < reach.maxX ? .stacked : .parked
    }

    /// The cell that draws `item`. A badge beside the icon lies inside the cell but
    /// outside the item's own frame.
    func cell(of item: Item) -> Cell? {
        cells?.first { cell in
            (cell.owner ?? item.owner) == item.owner
                && abs(cell.frame.midX - item.frame.midX) <= Self.slack
                && Self.cellWidthDifference.contains(cell.frame.width - item.frame.width)
        }
    }

    /// Whether a later reading still has `item` where this one has it. Without
    /// cells an item cannot be followed, so then nothing at all may have moved.
    func places(_ item: Item, like later: SystemOverflowLayout) -> Bool {
        guard let cell = cell(of: item), later.cells != nil else { return later == self }
        return later.cell(of: item) == cell
    }

    /// The items that did not fit, left to right as macOS would place them. Their
    /// frames carry no order, so it comes from `lastDistance`: how far from the
    /// clock's end each was when it was last drawn. One never drawn did not fit
    /// then either, so it goes further left; macOS adds a new item at the left end,
    /// so among those the last one listed goes first.
    func leftOut<Element>(_ elements: [Element], item: (Element) -> Item,
                          lastDistance: (Element) -> CGFloat? = { _ in nil }) -> [Element] {
        func placed(_ wanted: Placement) -> [Element] { with(wanted, in: elements, item: item).reversed() }
        let all = placed(.parked) + placed(.stacked)
        let known = all.compactMap { element in lastDistance(element).map { (element, $0) } }
        return all.filter { lastDistance($0) == nil } + known.sorted { $0.1 > $1.1 }.map(\.0)
    }

    func distanceFromEnd(_ item: Item) -> CGFloat {
        guard let indicator, indicator.midX > bar.midX else { return bar.maxX - item.frame.midX }
        return item.frame.midX - bar.minX
    }

    func drawn<Element>(_ elements: [Element], item: (Element) -> Item) -> [Element] {
        with(.drawn, in: elements, item: item)
    }

    // An item without a size has nothing to show, as before macOS 27.
    private func with<Element>(_ wanted: Placement, in elements: [Element], item: (Element) -> Item) -> [Element] {
        elements.filter {
            let item = item($0)
            return item.frame.width > 0 && item.frame.height > 0 && placement(of: item) == wanted
        }
    }
}

// MARK: - Layout actions

/// Bar changes waiting for an Accessibility press that cannot be cancelled.
struct OverflowLayoutActionQueue {
    private struct Entry {
        let collapseID: Int?
        let action: () -> Void
    }
    private var entries: [Entry] = []
    private let limit: Int

    init(limit: Int = 32) { self.limit = limit }
    var isFull: Bool { entries.count >= limit }

    mutating func enqueue(collapseID: Int? = nil, action: @escaping () -> Void) -> Bool {
        guard !isFull else { return false }
        entries.append(Entry(collapseID: collapseID, action: action))
        return true
    }

    mutating func popFirst() -> (() -> Void)? {
        entries.isEmpty ? nil : entries.removeFirst().action
    }
}

// MARK: - Settling

/// Reads the bar until it stops moving after an expand. Runs only after a click on
/// the arrow, never in the background. Blocks its thread: call it off the main one.
struct SystemOverflowSettler<Element> {
    /// On 27.2 a closed « was readable at most 281 ms after an expand.
    var minimumWait: TimeInterval = 0.3
    var interval: TimeInterval = 0.05
    var cap: TimeInterval = 2
    let readLayout: () -> SystemOverflowLayout?
    let readCells: (SystemOverflowLayout) -> [SystemOverflowLayout.Cell]?
    let readItems: () -> [Element]
    let item: (Element) -> SystemOverflowLayout.Item
    let isSame: (Element, Element) -> Bool
    var sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    // By the clock: while the bar moves, one read alone can take 0.2 s.
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    struct Reading {
        let layout: SystemOverflowLayout
        let items: [Element]
    }

    /// Nil when the menu bar could not be read. Two reads in a row must leave out
    /// the same items. A bar that never settles gives its last read: a wrong row
    /// closes on the next click, no row leaves the items out of reach.
    func run() -> Reading? {
        let start = now()
        var lastLayout: SystemOverflowLayout?
        var last: Reading?
        while now() - start < cap {
            sleep(interval)
            let layout = readLayout()
            defer { lastLayout = layout }
            guard now() - start >= minimumWait, var layout, layout == lastLayout else { continue }
            layout.cells = readCells(layout)
            let reading = Reading(layout: layout, items: readItems())
            defer { last = reading }
            guard let last, sameItemsLeftOut(last, reading) else { continue }
            return reading
        }
        return last
    }

    private func sameItemsLeftOut(_ a: Reading, _ b: Reading) -> Bool {
        let first = a.layout.leftOut(a.items, item: item)
        let second = b.layout.leftOut(b.items, item: item)
        return first.count == second.count && zip(first, second).allSatisfy(isSame)
    }
}

// MARK: - Before macOS 27

/// Every item has a window of its own there, drawn or not.
enum ItemWindows {
    /// How far apart the centres of an item and its window may be.
    static let tolerance: CGFloat = 3

    /// Whether `window` is the one `item` sits in. macOS pads the window, so the
    /// two share a centre and not a size (macOS 26.6: at most one point apart).
    static func isHost(_ window: CGRect, of item: CGRect) -> Bool {
        window.contains(CGPoint(x: item.midX, y: item.midY)) && abs(window.midX - item.midX) <= tolerance
    }

    /// Whether the two are one item's window and the copy macOS 26 made of it.
    private static func isCopy(_ a: CGRect, _ b: CGRect) -> Bool {
        a.size == b.size && abs(a.midX - b.midX) <= tolerance
    }

    /// After an expand the windows rest first, and for a moment some apps still
    /// report the place their item was parked at: an item without a window, and a
    /// left-out window without an item. One alone is an app that never answers.
    ///
    /// The copy of a window can stay behind at the old place (macOS 26.6), and
    /// then the late item does sit in one: a parked window as big as the left-out one.
    static func isMissingItems(_ items: [CGRect], leftOut: [CGRect], drawn: [CGRect], parked: [CGRect] = []) -> Bool {
        var leftOut = leftOut.filter { window in !drawn.contains { isCopy($0, window) } }
        var drawn = drawn, parked = parked
        var hasStrayItem = false
        var lateSizes: [CGSize] = []
        for item in items {
            if let host = drawn.firstIndex(where: { isHost($0, of: item) }) { drawn.remove(at: host) }
            else if let host = leftOut.firstIndex(where: { isHost($0, of: item) }) { leftOut.remove(at: host) }
            else if let host = parked.firstIndex(where: { isHost($0, of: item) }) { lateSizes.append(parked.remove(at: host).size) }
            else { hasStrayItem = true }
        }
        return leftOut.contains { hasStrayItem || lateSizes.contains($0.size) }
    }
}

/// Reads the items until the apps have caught up with their windows. Runs off
/// the main thread, once the windows themselves rest.
struct StatusWindowSettler<Window: Equatable, Element> {
    var interval: TimeInterval = 0.05
    var cap: TimeInterval = 1.5
    let readWindows: () -> [Window]
    let readItems: () -> [Element]
    let isMissingItems: ([Element], [Window]) -> Bool
    var sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    struct Reading {
        let windows: [Window]
        let items: [Element]
    }

    /// At the cap, the last read in which the windows stood still, if any: a row
    /// short of one slow app is better than none.
    func run() -> Reading? {
        let start = now()
        var last: Reading?
        while true {
            let windows = readWindows()
            let reading = Reading(windows: windows, items: readItems())
            if readWindows() == windows {
                if !isMissingItems(reading.items, windows) { return reading }
                last = reading
            }
            guard now() - start < cap else { return last }
            sleep(interval)
        }
    }
}

// MARK: - Reading MenuBarAgent

enum SystemOverflowReader {
    static let agentBundleIdentifier = "com.apple.MenuBarAgent"
    // The names 27.2 gives the button, closed and open. 27.0 gives it none; there
    // it is the only plain button beside the system's own extras.
    static let indicatorIdentifiers: Set<String> = ["menu-bar-overflow-indicator", "menu-bar-overflow-indicator-expanded"]
    private static let messagingTimeout: Float = 0.3

    /// One child of MenuBarAgent's status item area.
    struct Child: Equatable {
        let role: String?
        let identifier: String?
        let frame: CGRect
    }

    static func indicator(among children: [Child]) -> CGRect? {
        if let named = children.first(where: { $0.identifier.map(indicatorIdentifiers.contains) ?? false }) {
            return named.frame
        }
        let plain = children.filter { $0.role == kAXButtonRole as String && ($0.identifier ?? "").isEmpty }
        return plain.count == 1 ? plain[0].frame : nil
    }

    /// The menu bar in use. Nil when MenuBarAgent does not answer.
    static func layout(agentPID: pid_t) -> SystemOverflowLayout? {
        let agent = AXUIElementCreateApplication(agentPID)
        AXUIElementSetMessagingTimeout(agent, messagingTimeout)
        guard let value = attribute(agent, "AXExtrasMenuBar"), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let bar = value as! AXUIElement
        AXUIElementSetMessagingTimeout(bar, messagingTimeout)
        guard let barFrame = AccessibilityMenuBarInventory.frame(of: bar),
              let elements = attribute(bar, kAXChildrenAttribute as String) as? [AXUIElement] else { return nil }
        let children = elements.compactMap { element -> Child? in
            AXUIElementSetMessagingTimeout(element, messagingTimeout)
            guard let frame = AccessibilityMenuBarInventory.frame(of: element) else { return nil }
            return Child(role: attribute(element, kAXRoleAttribute as String) as? String,
                         identifier: attribute(element, kAXIdentifierAttribute as String) as? String,
                         frame: frame)
        }
        return SystemOverflowLayout(indicator: indicator(among: children), bar: barFrame)
    }

    /// The item cells of the window that draws `layout`: MenuBarAgent has one per
    /// display and Space, and only the one in use has its « where the layout has it.
    /// Without a « any of that display does: the cells then only size the pictures.
    static func cells(of layout: SystemOverflowLayout, agentPID: pid_t) -> [SystemOverflowLayout.Cell]? {
        let button = layout.indicator
        let inside = button ?? layout.bar
        let agent = AXUIElementCreateApplication(agentPID)
        AXUIElementSetMessagingTimeout(agent, messagingTimeout)
        guard let windows = attribute(agent, kAXWindowsAttribute as String) as? [AXUIElement] else { return nil }
        for window in windows {
            AXUIElementSetMessagingTimeout(window, messagingTimeout)
            guard let frame = AccessibilityMenuBarInventory.frame(of: window),
                  frame.contains(CGPoint(x: inside.midX, y: inside.midY)),
                  let children = attribute(window, kAXChildrenAttribute as String) as? [AXUIElement] else { continue }
            let cells = children.compactMap { child -> SystemOverflowLayout.Cell? in
                AXUIElementSetMessagingTimeout(child, messagingTimeout)
                return AccessibilityMenuBarInventory.frame(of: child).map { .init(frame: $0, owner: owner(of: child)) }
            }
            // Without any besides the button, the tree is not the one measured.
            if button == nil || cells.contains(where: { $0.frame == button }), cells.count > 1 { return cells }
        }
        return nil
    }

    // A cell belongs to MenuBarAgent; the element in it, to the app.
    private static func owner(of cell: AXUIElement) -> pid_t? {
        guard let content = (attribute(cell, kAXChildrenAttribute as String) as? [AXUIElement])?.first else { return nil }
        var pid: pid_t = 0
        return AXUIElementGetPid(content, &pid) == .success ? pid : nil
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
