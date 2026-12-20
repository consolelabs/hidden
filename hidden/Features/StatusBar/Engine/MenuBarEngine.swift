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

    // The app became the active one: macOS gives the bar to its new owner and
    // drops what a held restriction allowed, so every item except the app's own
    // leaves the bar until the same list is handed back.
    func reapplyHeldPresentation()

    // The position table changed under a hold MenuBarAgent already applied.
    // Activating that same list again is what makes it re-read the numbers.
    func refreshHeldLayout()

    /// - Parameter refreshExpanded: when the bar is already expanded, rebuild the
    ///   expanded hold so always-hidden icons appear or vanish immediately. Pass
    ///   `false` when a collapse follows right away: refreshing first races the
    ///   collapse and can leave the regular hidden section still showing.
    func updateAlwaysHiddenSection(enabled: Bool, separatorHidden: Bool, refreshExpanded: Bool)

    // Whether the user's ⌘-drag arrangement lets the engine hide anything: its
    // hiding boundary must sit on the hidden side of the arrow. The controller
    // does not collapse otherwise.
    var isArrangementValid: Bool { get }

    // Whether the always-hidden separator sits beyond the regular hidden section.
    var isAlwaysHiddenSeparatorPlaced: Bool { get }

    // Whether macOS has placed the items the arrangement checks read. Until then
    // those checks answer false.
    var isArrangementKnown: Bool { get }

    // After a hide that did not wait for the arrow. Returns true when the
    // follow-up has run, or there is nothing to follow up. False while the
    // arrow is still unplaced and the caller should ask again.
    func realignCollapsedBarToArrow() -> Bool

    // Applies the saved sections before any status item exists. The completion
    // runs on this turn when nothing was hidden. True when the restriction holds.
    func hideBeforeArrowExists(completion: @escaping (Bool) -> Void)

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

    // The deepest reveal: the bar stays expanded and the force-hidden icons come
    // back on top of the always-hidden section, until the next expand or collapse.
    // The always-hidden control's Option-click asks for it.
    func setForceHiddenRevealed(_ revealed: Bool)
    var isForceHiddenRevealed: Bool { get }

    // The palette opens a hidden app's own menu: this lets that one app's icon
    // show until `endTemporaryAllow`. `.alreadyShown` when nothing is hiding it,
    // `.unavailable` when the engine cannot lift one app (nothing changed then).
    func allowTemporarily(_ bundle: String, completion: @escaping (PaletteLift) -> Void)

    // Puts back what `allowTemporarily` lifted. Does nothing when the bar changed since.
    func endTemporaryAllow()
}

extension MenuBarEngine {
    var isHidingBlockedByOS: Bool { return false }
    var isArrangementKnown: Bool { return true }
    func realignCollapsedBarToArrow() -> Bool { return true }
    func hideBeforeArrowExists(completion: @escaping (Bool) -> Void) { completion(false) }
    var defersAutoCollapse: Bool { return false }
    var menuBarItemOwners: Set<String> { return [] }
    var hiddenSectionBundles: Set<String> { return [] }
    func userChangedBar() {}
    func separatorsHiddenForCollapse(current: Bool) -> Bool { return current }
    var offersShowEverything: Bool { return false }
    func setForceHiddenRevealed(_ revealed: Bool) {}
    var isForceHiddenRevealed: Bool { return false }
    func allowTemporarily(_ bundle: String, completion: @escaping (PaletteLift) -> Void) { completion(.unavailable) }
    func endTemporaryAllow() {}
    func reapplyHeldPresentation() {}
    func refreshHeldLayout() {}

    func updateAlwaysHiddenSection(enabled: Bool, separatorHidden: Bool) {
        updateAlwaysHiddenSection(enabled: enabled, separatorHidden: separatorHidden, refreshExpanded: true)
    }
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

// The controller owns and recreates the status items; engines only borrow them.
protocol MenuBarItemProvider: AnyObject {
    var toggleItem: NSStatusItem { get }
    var alwaysHiddenItem: NSStatusItem? { get }
}
