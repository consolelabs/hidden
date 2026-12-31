//
//  MenuBarEngine.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// StatusBarController decides WHAT the user wants (collapsed or expanded, which
// sections exist); an engine decides HOW the menu bar is made to do it. Keeping
// the mechanics here lets an OS release that changes menu-bar layout (#360) get
// its own engine without version checks spreading through the controller.
protocol MenuBarEngine: AnyObject {
    var state: MenuBarEngineState { get }

    // True once macOS refused the restriction for good. The engine then answers
    // every collapse at once, so the controller stops its auto-collapse retries.
    var isHidingBlockedByOS: Bool { get }

    func collapse(completion: @escaping (CollapseResult) -> Void)
    func expand()

    func updateAlwaysHiddenSection(enabled: Bool, separatorHidden: Bool)

    // Whether the user's ⌘-drag arrangement lets the engine hide anything: its
    // hiding boundary must sit on the hidden side of the arrow. The controller
    // does not collapse otherwise.
    var isArrangementValid: Bool { get }

    // Whether the always-hidden separator sits beyond the regular hidden section.
    var isAlwaysHiddenSeparatorPlaced: Bool { get }

    // Whether macOS has placed the items the arrangement checks read. Until then
    // those checks answer false, so the launch collapse waits for this.
    var isArrangementKnown: Bool { get }

    // Display geometry changed. Re-applies each hidden section to the live items,
    // so a hot-plug does not leave a stale length behind (PR #354).
    func invalidateLayout()

    // macOS 27: a clock click expanded the bar for Notification Center, which is
    // still open; auto-collapse waits.
    var defersAutoCollapse: Bool { get }

    // Bundles whose items the engine last read in the menu bar, so auto-collapse
    // can tell a menu-bar app's popup window. Empty when the engine reads none.
    var menuBarItemOwners: Set<String> { get }

    // Bundles the last read put in the hidden section: what an expand brings back
    // onto the bar. Empty when the engine reads none.
    var hiddenSectionBundles: Set<String> { get }

    // The user expanded or collapsed the bar, so a clock click no longer
    // collapses it when Notification Center closes.
    func userChangedBar()

    // The "hide separators" state a collapse should leave behind. True when the
    // engine keeps the always-hidden section hidden on every expand, so
    // Option-click shows it only until the next collapse.
    func separatorsHiddenForCollapse(current: Bool) -> Bool

    // Whether the arrow's menu offers "Show everything" (expand and show the
    // always-hidden section), the recovery for icons lost there.
    var offersShowEverything: Bool { get }

    // The palette opens a hidden app's own menu: this lets that one app's icon
    // show until `endTemporaryAllow`. `.alreadyShown` when nothing is hiding it,
    // `.unavailable` when the engine cannot lift one app (nothing changed then).
    func allowTemporarily(_ bundle: String, completion: @escaping (PaletteLift) -> Void)

    // Puts back what `allowTemporarily` lifted. Does nothing when the bar changed since.
    func endTemporaryAllow()

    // Hidden Bar itself is changing the bar, or presentation mode holds it, so an
    // arrow without a place says nothing about macOS.
    var isMovingItems: Bool { get }
}

extension MenuBarEngine {
    var isHidingBlockedByOS: Bool { return false }
    var isArrangementKnown: Bool { return true }
    var defersAutoCollapse: Bool { return false }
    var menuBarItemOwners: Set<String> { return [] }
    var hiddenSectionBundles: Set<String> { return [] }
    func userChangedBar() {}
    func separatorsHiddenForCollapse(current: Bool) -> Bool { return current }
    var offersShowEverything: Bool { return false }
    func allowTemporarily(_ bundle: String, completion: @escaping (PaletteLift) -> Void) { completion(.unavailable) }
    func endTemporaryAllow() {}
    var isMovingItems: Bool { return false }
}

enum MenuBarEngineState {
    case expanded
    case calibrating
    case collapsed
    case unavailable
}

// Why a click left nothing hidden, in a form the controller can show without
// reading the engine's log lines. Names are the ones the user sees.
enum NoHideReason: Equatable {
    case outsideApplications
    case unkeepableIcons(names: [String])
    case accessibilityNeeded
    // Every icon sits right of the arrow, so the hidden sections are empty.
    case everythingRightOfArrow
    // This macOS version refuses the restriction hiding needs; nothing the user does changes it.
    case macOSBlocksHiding

    // What "once per reason" counts: the names may differ between attempts.
    enum Kind: Hashable {
        case outsideApplications, unkeepableIcons, accessibilityNeeded, everythingRightOfArrow, macOSBlocksHiding
    }

    var kind: Kind {
        switch self {
        case .outsideApplications: return .outsideApplications
        case .unkeepableIcons: return .unkeepableIcons
        case .accessibilityNeeded: return .accessibilityNeeded
        case .everythingRightOfArrow: return .everythingRightOfArrow
        case .macOSBlocksHiding: return .macOSBlocksHiding
        }
    }
}

enum CollapseResult: Equatable {
    case collapsed
    // Nothing hidden and no reason the user can act on (transient or unknown).
    case unavailable
    // Nothing hidden, the bar stays expanded, and the user can change why.
    case refused(NoHideReason)
    // The bar collapsed, but there was nothing left of the arrow to hide.
    case collapsedNothingHidden

    var noHideReason: NoHideReason? {
        switch self {
        case .refused(let reason): return reason
        case .collapsedNothingHidden: return .everythingRightOfArrow
        case .collapsed, .unavailable: return nil
        }
    }
}

enum MenuBarOrder {
    // True when `item` sits on the hidden side of `boundary`: to its left in a
    // left-to-right layout, to its right otherwise. False when either is not on
    // screen, since nothing can be judged then.
    static func isItem(_ item: NSStatusItem?, onHiddenSideOf boundary: NSStatusItem?) -> Bool {
        return isOrigin(origin(of: item), onHiddenSideOf: origin(of: boundary),
                        leftToRight: Constant.isUsingLTRLanguage)
    }

    static func isPlaced(_ item: NSStatusItem?) -> Bool {
        return isPlaced(origin(of: item))
    }

    // macOS 26 reports every status item at (0, 0) for about a second after
    // launch, before it places them (#336). Two unplaced items compare equal and
    // would pass, so a collapse could run on a saved order that has the arrow
    // inside the hidden zone and hide the arrow itself.
    static func isPlaced(_ origin: CGPoint?) -> Bool {
        guard let origin = origin else { return false }
        return origin != .zero
    }

    static func isOrigin(_ item: CGPoint?, onHiddenSideOf boundary: CGPoint?, leftToRight: Bool) -> Bool {
        guard let item = item, let boundary = boundary, isPlaced(item), isPlaced(boundary) else { return false }
        return leftToRight ? boundary.x >= item.x : boundary.x <= item.x
    }

    private static func origin(of item: NSStatusItem?) -> CGPoint? {
        return item?.button?.window?.frame.origin
    }
}

/// Whether anything is hidden, for the status card. In doubt something is.
enum HiddenSide {
    /// Separator engine: no icon sits beyond the separator. The status bar controller sets it.
    static var isEmpty: () -> Bool = { false }

    /// `windows` are the menu bar items of all apps, `own` the ones Hidden Bar put there itself.
    static func isEmpty(beyond separator: CGRect?, own: [CGRect], windows: [CGRect], leftToRight: Bool) -> Bool {
        // The clock is always in the list, so an empty one was not read.
        guard let separator, MenuBarOrder.isPlaced(separator.origin), !windows.isEmpty else { return false }
        return !windows.contains { window in
            guard window.width > 0, !own.contains(where: { abs($0.minX - window.minX) < 1 && abs($0.width - window.width) < 1 }) else { return false }
            return leftToRight ? window.midX < separator.minX : window.midX > separator.maxX
        }
    }

    /// Native engine. The row for the macOS items is no app, and macOS hides those whatever it says.
    static func holdsAnApp(_ sections: [String: MenuBarSection]) -> Bool {
        sections.contains { $0.key != MenuBarLayoutResolver.systemExtrasBundle && $0.value != .visible }
    }
}

enum ArrowPlacement {
    case placed
    case missing
    // The bar is off screen or changing: a missing place proves nothing.
    case unknown

    static func read(arrow: CGRect?, displays: [MenuBarDisplay], menuBarIsShown: Bool, isMovingItems: Bool) -> ArrowPlacement {
        guard let arrow = arrow else { return .unknown }
        if isParkedForOverflow(arrow) || NativeVisibilityEngine.isPlaced(arrow: arrow, displays: displays) { return .placed }
        return menuBarIsShown && !isMovingItems ? .missing : .unknown
    }

    // macOS 27 parks an item it moved into its « button at (0, -30), off the main
    // display. A display below the main one can hold that point.
    static func isParkedForOverflow(_ frame: CGRect) -> Bool {
        return abs(frame.minX) < 1 && abs(frame.minY + 30) < 1
    }
}

// Tells Settings when macOS has given the arrow no place for a while: Hidden Bar
// is off in System Settings > Menu Bar, or another app holds the hiding. It looks
// once a second only while the arrow has no place.
final class ArrowPlacementWatch {
    static let shared = ArrowPlacementWatch()
    // One look a second. Looks are counted, not time, so sleep adds nothing.
    static let looksUntilMissing = 5

    private(set) var isMissing = false
    private var looks = 0
    private var read: () -> ArrowPlacement = { .unknown }
    private var timer: Timer?
    private var moveObserver: NSObjectProtocol?

    deinit {
        timer?.invalidate()
        moveObserver.map(NotificationCenter.default.removeObserver)
    }

    func start(arrowWindow: NSWindow?, read: @escaping () -> ArrowPlacement) {
        self.read = read
        moveObserver.map(NotificationCenter.default.removeObserver)
        moveObserver = arrowWindow.map {
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: $0, queue: .main) { [weak self] _ in
                self?.check()
            }
        }
        check()
    }

    // Outside the count: ends the note at once, or starts the looks.
    func check() { update(counting: false) }

    func look() { update(counting: true) }

    private func update(counting: Bool) {
        let placement = read()
        if placement == .placed {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
            timer?.tolerance = 0.2
        }
        if placement != .missing { looks = 0 } else if counting { looks += 1 }
        let missing = looks >= Self.looksUntilMissing
        guard missing != isMissing else { return }
        isMissing = missing
        NSLog("ArrowPlacementWatch: macOS gives the arrow \(missing ? "no place" : "a place again, or the menu bar is off screen")")
        NotificationCenter.default.post(name: .arrowPlacementChanged, object: nil)
    }
}

extension Notification.Name {
    static let arrowPlacementChanged = Notification.Name("arrowPlacementChanged")
}

// The controller owns and recreates the status items; engines only borrow them.
protocol MenuBarItemProvider: AnyObject {
    var toggleItem: NSStatusItem { get }
    var separatorItem: NSStatusItem { get }
    var alwaysHiddenItem: NSStatusItem? { get }
}
