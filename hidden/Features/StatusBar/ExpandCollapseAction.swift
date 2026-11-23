//
//  ExpandCollapseAction.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// What a press on the expand/collapse button should do. Kept as a pure mapping
// so the decision is unit-testable without a live status item or a real NSEvent.
enum ExpandCollapseAction: CaseIterable {
    case toggle
    case contextMenu
    case toggleSeparators
    // Shift: the app switches between active and inactive, and nothing else.
    case toggleFullBar
    // A drag, or the unused half of a left/right gesture.
    case ignore

    // Only a plain click that expands the bar may follow with the arrivals
    // question. A right-click shows the context menu and nothing else.
    var mayShowArrivalsPrompt: Bool { self == .toggle }

    // The context menu is the only thing on screen when it opens: a popover
    // hanging from the arrow closes first instead of vanishing under the menu.
    var closesArrowPopovers: Bool { self == .contextMenu }
}

// What a plain right-click on the arrow does (Settings › Advanced). Before 1.11
// it showed the always-hidden icons; since then it opens the menu. The raw value
// is what Preferences stores.
enum RightClickAction: String, CaseIterable {
    case showMenu
    case showAlwaysHidden

    static let `default`: RightClickAction = .showMenu

    /// Anything unknown or missing reads as the default.
    init(storedValue: String?) {
        self = storedValue.flatMap(RightClickAction.init(rawValue:)) ?? .default
    }
}

enum ExpandCollapseActionResolver {
    // On macOS 27 the mouse-up event a status bar button hands to its action
    // carries empty modifier flags even while Option is held (#434), so the live
    // keyboard state is consulted as well.
    static func isOptionPressed(eventFlags: NSEvent.ModifierFlags?, liveFlags: NSEvent.ModifierFlags) -> Bool {
        return (eventFlags?.contains(.option) ?? false) || liveFlags.contains(.option)
    }

    // Same live-flags fallback as Option, for the Shift full-bar click.
    static func isShiftPressed(eventFlags: NSEvent.ModifierFlags?, liveFlags: NSEvent.ModifierFlags) -> Bool {
        return (eventFlags?.contains(.shift) ?? false) || liveFlags.contains(.shift)
    }

    // A nil event type means there is no real NSEvent behind the press: assistive
    // synthesis (VoiceOver AXPress), or a release the status item's own tracking
    // consumed and the click watchdog recovered. Treat it as a plain left click so
    // VoiceOver users can toggle the bar at all, but keep Option and Shift: a
    // recovered release must not turn an Option-click into a plain one, nor a
    // Shift-click (only reaches the watchdog on an expanded bar) into a collapse.
    // Left: the controller passes mouse-down to expand and mouse-up to collapse.
    // Right-click is handled on mouse-down. Drags and right mouse-up are ignored.
    // With right-click set to show the always-hidden icons, the two swap: a
    // right-click toggles them and Option-right-click opens the menu.
    static func action(eventType: NSEvent.EventType?, optionPressed: Bool, shiftPressed: Bool = false,
                       rightClick: RightClickAction = .default) -> ExpandCollapseAction {
        guard let eventType = eventType else {
            if optionPressed { return .toggleSeparators }
            return shiftPressed ? .toggleFullBar : .toggle
        }
        switch eventType {
        case .leftMouseDragged, .rightMouseUp, .rightMouseDragged: return .ignore
        default: break
        }
        if eventType == .rightMouseDown && rightClick == .showAlwaysHidden {
            return optionPressed ? .contextMenu : .toggleSeparators
        }
        if optionPressed { return .toggleSeparators }
        switch eventType {
        case .leftMouseDown, .leftMouseUp: return shiftPressed ? .toggleFullBar : .toggle
        case .rightMouseDown: return .contextMenu
        default: return .toggleSeparators
        }
    }
}

// What the full menu bar option needs from the app to make it the active one.
// A seam so the choice of API is unit-testable without activating a real app.
protocol FullBarActivating {
    func activateIgnoringOtherApps()
    func activateFromFrontApp()
}

extension NSApplication: FullBarActivating {
    func activateIgnoringOtherApps() {
        activate(ignoringOtherApps: true)
    }

    // From macOS 14 a plain activate() is also ignored when another app is
    // frontmost, so name the front app as the one to take the active state from.
    func activateFromFrontApp() {
        guard #available(macOS 14.0, *) else { return }
        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current,
           NSRunningApplication.current.activate(from: front, options: []) {
            return
        }
        activate()
    }
}

enum FullBarActivation {
    // From macOS 14 activate(ignoringOtherApps:) and a plain activate() are
    // ignored (cooperative activation), so the full menu bar option never took
    // focus and the front app's menus kept the bar (#142). Older systems keep
    // the old call.
    static var usesCooperativeActivation: Bool {
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0))
    }

    static func activate(_ app: FullBarActivating, cooperative: Bool = usesCooperativeActivation) {
        if cooperative {
            app.activateFromFrontApp()
        } else {
            app.activateIgnoringOtherApps()
        }
    }
}
