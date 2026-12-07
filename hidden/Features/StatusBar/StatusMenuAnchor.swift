//
//  StatusMenuAnchor.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

/// One display, in AppKit screen coordinates (bottom-left origin).
struct ScreenGeometry: Equatable {
    var frame: NSRect
    var visibleFrame: NSRect
    var safeAreaTop: CGFloat

    init(frame: NSRect, visibleFrame: NSRect, safeAreaTop: CGFloat = 0) {
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
    }

    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visibleFrame: screen.visibleFrame, safeAreaTop: screen.safeAreaInsets.top)
    }

    static func current() -> [ScreenGeometry] {
        return NSScreen.screens.map(ScreenGeometry.init)
    }

    /// The menu bar's height on this display. With the menu bar set to hide, the
    /// visible frame reaches the top of the screen and the gap reads 0, so the
    /// notch inset and the system thickness are the floor.
    func menuBarHeight(defaultThickness: CGFloat) -> CGFloat {
        return max(frame.maxY - visibleFrame.maxY, safeAreaTop, defaultThickness)
    }
}

/// Where to open the status item's context menu, in screen coordinates.
///
/// A status item's window sits in the menu bar. With the menu bar set to hide,
/// macOS parks that window above the display, so its own frame no longer says
/// where the bar is, and the screen's visible frame reaches the top, so it does
/// not either. The anchor is the window's bottom-left corner, held at or below
/// the bar's lower edge of the display the click came from. The window's own
/// height joins the bar-height floor: it is the bar's height even while parked,
/// and NSStatusBar.system.thickness can read less than the bar (22 against 30
/// on macOS 27).
enum StatusMenuAnchor {
    /// AppKit draws the menu window this far above the point it is popped up
    /// at; the anchor drops by the same amount so the menu's top lands on the
    /// bar's lower edge.
    static let menuTopPadding: CGFloat = 5

    static func point(buttonWindowFrame: NSRect, screens: [ScreenGeometry], pointer: NSPoint,
                      defaultThickness: CGFloat = NSStatusBar.system.thickness) -> NSPoint {
        guard let screen = screen(for: buttonWindowFrame, in: screens, pointer: pointer) else {
            return NSPoint(x: buttonWindowFrame.minX, y: buttonWindowFrame.minY - menuTopPadding)
        }
        let barHeight = screen.menuBarHeight(defaultThickness: max(defaultThickness, buttonWindowFrame.height))
        let y = min(buttonWindowFrame.minY, screen.frame.maxY - barHeight) - menuTopPadding
        let x = min(max(buttonWindowFrame.minX, screen.frame.minX), screen.frame.maxX - 1)
        return NSPoint(x: x, y: y)
    }

    // The display whose x-range holds the button; the pointer's display settles
    // displays stacked in one column, else the pointer's display alone, else the
    // primary one (the first screen).
    private static func screen(for buttonWindowFrame: NSRect, in screens: [ScreenGeometry], pointer: NSPoint) -> ScreenGeometry? {
        let sameColumn = screens.filter { buttonWindowFrame.midX >= $0.frame.minX && buttonWindowFrame.midX < $0.frame.maxX }
        if let hit = sameColumn.first(where: { $0.frame.contains(pointer) }) ?? sameColumn.first { return hit }
        return screens.first(where: { $0.frame.contains(pointer) }) ?? screens.first
    }
}
