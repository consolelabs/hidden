//
//  PinnedDragMonitor.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

#if HIDDENBAR_NATIVE_VISIBILITY

/// Watches ⌘-drags in the menu bar and writes pinned sections as soon as the
/// mouse goes up — no need to wait for the next collapse.
///
/// - Dragging an app across the separators updates that app's section.
/// - Dragging Hidden Bar's own control items (arrow / always-hidden separator)
///   re-zones every readable inventory item against the new boundaries.
/// A drag saves the icons whose MenuBarAgent numbers changed. Icons it left
/// alone are written back to their saved numbers.
final class PinnedDragMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var dragStart: CGPoint?
    private var dragDidMove = false
    private var commandDrag = false
    private var applying = false

    private let isEnabled: () -> Bool
    private let inventory: MenuBarInventoryProviding
    private let arrowFrame: () -> CGRect?
    private let alwaysHiddenFrame: () -> CGRect?
    private let ownBundleIdentifier: String?
    private let ignoringDrags: () -> Set<String>
    private let currentSection: (String) -> MenuBarSection?
    private let apply: (MenuBarSection, String) -> Void
    private let applyMany: ([(section: MenuBarSection, bundle: String)]) -> Void
    private let canRezoneAll: () -> Bool
    private let isLTR: () -> Bool
    /// Brief wait so AppKit has committed the control item's new frame after ⌘-drag.
    var boundarySettleDelay: TimeInterval = 0.12
    var scheduleAfter: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }

    init(isEnabled: @escaping () -> Bool,
         inventory: MenuBarInventoryProviding = AccessibilityMenuBarInventory(),
         arrowFrame: @escaping () -> CGRect?,
         alwaysHiddenFrame: @escaping () -> CGRect?,
         ownBundleIdentifier: String? = Bundle.main.bundleIdentifier,
         ignoringDrags: @escaping () -> Set<String>,
         currentSection: @escaping (String) -> MenuBarSection?,
         apply: @escaping (MenuBarSection, String) -> Void,
         applyMany: @escaping ([(section: MenuBarSection, bundle: String)]) -> Void = { _ in },
         canRezoneAll: @escaping () -> Bool = { true },
         isLTR: @escaping () -> Bool = { Constant.isUsingLTRLanguage }) {
        self.isEnabled = isEnabled
        self.inventory = inventory
        self.arrowFrame = arrowFrame
        self.alwaysHiddenFrame = alwaysHiddenFrame
        self.ownBundleIdentifier = ownBundleIdentifier
        self.ignoringDrags = ignoringDrags
        self.currentSection = currentSection
        self.apply = apply
        self.applyMany = applyMany
        self.canRezoneAll = canRezoneAll
        self.isLTR = isLTR
    }

    func start() {
        guard globalMonitor == nil else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handle(event)
            return event
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        dragStart = nil
        dragDidMove = false
        commandDrag = false
        MenuBarPositionSync.userIsDragging = false
    }

    deinit { stop() }

    private func menuBarBands() -> [ScreenBand] {
        ScreenBand.live()
    }

    private func handle(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            guard isInMenuBar(mouse) else { return }
            dragStart = mouse
            dragDidMove = false
            commandDrag = event.modifierFlags.contains(.command)
            MenuBarPositionSync.dragTouchedFile = false
            MenuBarPositionSync.userIsDragging = true
            MenuBarPositionSync.setPreferredDragBundle(nil)
            MenuBarPositionSync.beginDragSession()
            captureDragBundle(at: mouse)
        case .leftMouseDragged:
            guard let start = dragStart else { return }
            guard isInMenuBar(mouse) || isInMenuBar(start) else {
                dragStart = nil
                dragDidMove = false
                commandDrag = false
                MenuBarPositionSync.userIsDragging = false
                return
            }
            dragDidMove = true
        case .leftMouseUp:
            guard let start = dragStart else { return }
            defer {
                dragStart = nil
                dragDidMove = false
                commandDrag = false
                MenuBarPositionSync.userIsDragging = false
            }
            let command = commandDrag
            let moved = dragDidMove
                || MenuBarPositionSync.pointerMoved(from: start, to: mouse)
                || MenuBarPositionSync.dragTouchedFile
            MenuBarPositionSync.dragTouchedFile = false
            if moved { MenuBarPositionSync.noteDragEnded() }
            let bundleHint = moved ? MenuBarPositionSync.draggedBundleHint() : nil
            guard command, moved, isEnabled() else { return }
            finishDrag(start: start, end: mouse, bundleHint: bundleHint)
        default:
            break
        }
    }

    private func isInMenuBar(_ point: CGPoint) -> Bool {
        MenuBarBand.contains(point, in: menuBarBands())
    }

    private func captureDragBundle(at point: CGPoint) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let ax = MenuBarBand.accessibilityPoint(fromAppKit: point, primaryScreenHeight: primaryHeight)
        inventory.snapshot { items in
            let bundle = PinnedDragApply.hitBundle(at: ax, in: items, excluding: self.ownBundleIdentifier)
            MenuBarPositionSync.setPreferredDragBundle(bundle)
        }
    }

    private func finishDrag(start: CGPoint, end: CGPoint, bundleHint: String?) {
        guard !applying else { return }
        let arrowAtStart = arrowFrame()
        let alwaysAtStart = alwaysHiddenFrame()
        if PinnedDragApply.isControlDrag(startBundle: bundleHint, ownBundle: ownBundleIdentifier,
                                         startPoint: start, arrow: arrowAtStart, alwaysHidden: alwaysAtStart) {
            // Hidden icons report stale frames, so re-zoning everyone from a
            // collapsed bar writes the wrong section for each app.
            guard canRezoneAll() else { return }
            finishControlBoundaryDrag()
            return
        }
        guard let arrow = arrowAtStart else { return }
        applying = true
        let alwaysHidden = alwaysAtStart
        let ltr = isLTR()
        let locks = ignoringDrags()
        let own = ownBundleIdentifier
        let places = agentPlaces(separatorEnabled: alwaysHidden != nil)
        let finish: ([MenuBarInventoryItem]) -> Void = { [weak self] items in
            DispatchQueue.main.async {
                defer { self?.applying = false }
                guard let self else { return }
                self.applyIconDrag(start: start, end: end, bundleHint: bundleHint, arrow: arrow,
                                   alwaysHidden: alwaysHidden, isLTR: ltr, locks: locks, own: own,
                                   places: places, items: items)
            }
        }
        if let hint = bundleHint, places.arrow != nil, places.byBundle[hint] != nil {
            finish([])
        } else {
            var scope = Set(places.byBundle.keys)
            if let bundleHint { scope.insert(bundleHint) }
            inventory.snapshot(onlyBundles: scope, completion: finish)
        }
    }

    private func applyIconDrag(start: CGPoint, end: CGPoint, bundleHint: String?,
                               arrow: CGRect, alwaysHidden: CGRect?, isLTR: Bool,
                               locks: Set<String>, own: String?,
                               places: (byBundle: [String: Double], arrow: Double?, separator: Double?),
                               items: [MenuBarInventoryItem]) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let axEnd = MenuBarBand.accessibilityPoint(fromAppKit: end, primaryScreenHeight: primaryHeight)
        let axStart = MenuBarBand.accessibilityPoint(fromAppKit: start, primaryScreenHeight: primaryHeight)
        let bundle = bundleHint
            ?? PinnedDragApply.hitBundle(at: axEnd, in: items, excluding: own)
            ?? PinnedDragApply.hitBundle(at: axStart, in: items, excluding: own)
        guard let bundle else { return }
        if let position = places.byBundle[bundle], let arrowPosition = places.arrow {
            let section = MenuBarPositionSync.section(of: position, arrow: arrowPosition,
                                                     separator: places.separator)
            let current = currentSection(bundle)
            guard PinnedDragApply.shouldApply(bundle: bundle, newSection: section, current: current,
                                              ignoringDrags: locks) else { return }
            NSLog("PinnedDrag: \(bundle) \(String(describing: current)) -> \(section)")
            apply(section, bundle)
            return
        }
        guard let frame = items.filter({ $0.bundleIdentifier == bundle && !$0.isUnreadable })
                .max(by: { $0.frame.midX < $1.frame.midX })?.frame
        else { return }
        guard let projected = projectedBoundaries(arrow: arrow, alwaysHidden: alwaysHidden,
                                                   itemAccessibilityFrame: frame, isLTR: isLTR)
        else { return }
        let section = PinnedDragApply.section(of: frame, arrow: projected.arrow,
                                              alwaysHidden: projected.alwaysHidden, isLTR: isLTR)
        let current = currentSection(bundle)
        guard PinnedDragApply.shouldApply(bundle: bundle, newSection: section, current: current,
                                          ignoringDrags: locks) else { return }
        NSLog("PinnedDrag: \(bundle) \(String(describing: current)) -> \(section)")
        apply(section, bundle)
    }

    /// Separators moved: wait for frames to settle, then re-zone every readable app.
    private func finishControlBoundaryDrag() {
        applying = true
        let locks = ignoringDrags()
        let own = ownBundleIdentifier
        let ltr = isLTR()
        scheduleAfter(boundarySettleDelay) { [weak self] in
            guard let self else { return }
            guard let arrow = self.arrowFrame() else {
                self.applying = false
                return
            }
            let alwaysHidden = self.alwaysHiddenFrame()
            let places = self.agentPlaces(separatorEnabled: alwaysHidden != nil)
            let applyUpdates: ([MenuBarInventoryItem]) -> Void = { [weak self] items in
                DispatchQueue.main.async {
                    defer { self?.applying = false }
                    guard let self else { return }
                    let sample = items.first(where: { !$0.isUnreadable })?.frame
                    let projected = self.projectedBoundaries(arrow: arrow, alwaysHidden: alwaysHidden,
                                                             itemAccessibilityFrame: sample, isLTR: ltr)
                    guard projected != nil || places.arrow != nil else { return }
                    let updates = PinnedDragApply.updatesAfterBoundaryMove(
                        items: items,
                        arrow: projected?.arrow ?? arrow,
                        alwaysHidden: projected?.alwaysHidden ?? alwaysHidden,
                        isLTR: ltr,
                        excluding: own,
                        currentSection: self.currentSection,
                        ignoringDrags: locks,
                        positions: places.byBundle,
                        arrowPosition: places.arrow,
                        separatorPosition: places.separator)
                    guard !updates.isEmpty else { return }
                    NSLog("PinnedDrag: control boundary moved; updating \(updates.count) apps \(updates.map(\.bundle))")
                    self.applyMany(updates.map { (section: $0.section, bundle: $0.bundle) })
                    MenuBarPositionSync.relayoutAfterControlBoundaryMoveFromAgent()
                }
            }
            if places.arrow != nil, !places.byBundle.isEmpty {
                applyUpdates([])
            } else {
                self.inventory.snapshot(completion: applyUpdates)
            }
        }
    }

    private func projectedBoundaries(arrow: CGRect, alwaysHidden: CGRect?,
                                     itemAccessibilityFrame: CGRect?,
                                     isLTR: Bool) -> (arrow: CGRect, alwaysHidden: CGRect?)? {
        let displays = MenuBarDisplay.current()
        guard let arrowDisplay = MenuBarDisplay.containing(appKitFrame: arrow, in: displays) else { return nil }
        let itemDisplay = itemAccessibilityFrame.flatMap {
            MenuBarDisplay.containing(accessibilityFrame: $0, in: displays)
        } ?? arrowDisplay
        let projectedArrow = MenuBarLayoutResolver.projected(arrow, from: arrowDisplay, to: itemDisplay, isLTR: isLTR)
        let projectedAlways = alwaysHidden.flatMap { ah -> CGRect? in
            guard let ahDisplay = MenuBarDisplay.containing(appKitFrame: ah, in: displays) else { return nil }
            return MenuBarLayoutResolver.projected(ah, from: ahDisplay, to: itemDisplay, isLTR: isLTR)
        }
        return (projectedArrow, projectedAlways)
    }

    /// MenuBarAgent's numbers. The separator number only counts while that
    /// section is on; otherwise everything past the arrow is hidden.
    private func agentPlaces(separatorEnabled: Bool) -> (byBundle: [String: Double], arrow: Double?, separator: Double?) {
        guard let values = MenuBarTrailingPositions.loadAgent()?.values else {
            return ([:], nil, nil)
        }
        let table = MenuBarTrailingPositions(values: values)
        var byBundle: [String: Double] = [:]
        for bundle in MenuBarPositionSync.statusBundles(in: values) {
            if let position = table.mostVisiblePosition(bundle: bundle) {
                byBundle[bundle] = position
            }
        }
        return (byBundle,
                values[MenuBarPositionSync.arrowKey],
                separatorEnabled ? values[MenuBarPositionSync.separatorKey] : nil)
    }
}

#endif
