//
//  OverflowBarPanel.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// A second row of status items under the menu bar. Knows nothing about them:
// the caller supplies captured images and does the pressing, this file only
// draws, places and dismisses the panel.

// MARK: - Model

/// One status item. `image` is the item's own picture as captured from the menu
/// bar, sized in points, or its app's icon when there is no capture. An app icon
/// goes through `init(id:title:appIcon:)`, so the panel can say that it is one.
struct OverflowBarItem {
    let id: String
    /// The item's name, already localized by its owner.
    let title: String
    let image: NSImage
    let isAppIcon: Bool
    /// False for an item that is known to be there but cannot be pressed safely,
    /// such as one that cannot be told apart from another. It stays in the row,
    /// dimmed, and says so; the host is never asked to press it.
    var isAvailable = true

    static let appIconSize = NSSize(width: 18, height: 18)

    init?(id: String, title: String, image: NSImage) {
        self.init(id: id, title: title, image: image, isAppIcon: false)
    }

    /// The labeled stand-in for an item that could not be captured.
    init?(id: String, title: String, appIcon: NSImage) {
        // A copy: sizing a shared icon would resize it for every other user of it.
        guard appIcon.isValid, let icon = appIcon.copy() as? NSImage else { return nil }
        icon.size = Self.appIconSize
        self.init(id: id, title: title, image: icon, isAppIcon: true)
    }

    /// Tooltip and VoiceOver label: the title, saying so when the picture is the app's icon.
    var label: String { isAppIcon ? String(format: "%@ (app icon)".localized, title) : title }

    private init?(id: String, title: String, image: NSImage, isAppIcon: Bool) {
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        self.isAppIcon = isAppIcon
        self.id = id
        self.title = title
        self.image = image
    }
}

struct OverflowBarModel {
    /// Left to right, as in the menu bar. The first of two equal ids wins.
    let items: [OverflowBarItem]
    /// The panel's VoiceOver name, already localized.
    let accessibilityLabel: String
    /// The menu bar's appearance. Captured pixels keep the bar's own colors, so
    /// white glyphs from a dark bar need a dark panel. Nil follows the system.
    let appearance: NSAppearance?

    init(items: [OverflowBarItem], accessibilityLabel: String, appearance: NSAppearance? = nil) {
        var seen = Set<String>()
        self.items = items.filter { seen.insert($0.id).inserted }
        self.accessibilityLabel = accessibilityLabel
        self.appearance = appearance
    }

    /// Where the keyboard starts: the first item that can be pressed, else the first.
    var initialID: String? { (items.first(where: \.isAvailable) ?? items.first)?.id }
}

enum OverflowBarAction {
    case press
    case showMenu
}

/// What the backend reports. `accepted` closes the panel and claims nothing
/// more; `rejected` marks the item as failed and says so.
enum OverflowBarActivationResult {
    case accepted
    case rejected
}

enum OverflowBarDismissReason: Equatable {
    case escape
    case outsideClick
    case lostFocus
    case spaceChanged
    case displaysChanged
    /// The Mac or its screens went to sleep, or the user session switched away.
    case sleep
    /// The backend accepted the press, so a menu may be open: do not hide the
    /// real item again until that menu closes.
    case activated
    case noItems
    case requested
}

/// What the panel asks of the rest of the app. All calls are on the main thread.
struct OverflowBarHost {
    /// The status item's window frame in AppKit screen coordinates, nil when it
    /// is not on screen. A click inside it does not dismiss the panel, so the
    /// status item's own action can call `toggle` without reopening it.
    var anchorFrame: () -> CGRect?
    /// Presses the real item. Call back once, on the main thread. No answer
    /// within `activationTimeout` counts as `rejected`, and a later one is
    /// ignored; the panel cannot cancel a press that is already under way.
    var activate: (_ id: String, _ action: OverflowBarAction,
                   _ completion: @escaping (OverflowBarActivationResult) -> Void) -> Void
    var didDismiss: (OverflowBarDismissReason) -> Void = { _ in }
}

// MARK: - Pure logic

enum OverflowBarLayout {
    /// The panel hugs its content until it would leave the display, then scrolls.
    static func panelWidth(content: CGFloat, on screen: PaletteScreen) -> CGFloat {
        return min(content, max(screen.visibleFrame.width - 2 * PalettePlacement.edgeMargin, 1))
    }

    /// The display whose menu bar holds the anchor, else the one with the
    /// pointer. With stacked displays an anchor parked above the lower one also
    /// lies inside the upper one, so being in the menu bar band counts first.
    static func screen(anchor: CGRect?, pointer: CGPoint, in screens: [PaletteScreen],
                       defaultThickness: CGFloat = NSStatusBar.system.thickness) -> PaletteScreen? {
        if let anchor {
            let hosts = screens.filter { PalettePlacement.isArrow(anchor, on: $0, menuBarHeight: defaultThickness) }
            let center = CGPoint(x: anchor.midX, y: anchor.midY)
            if let host = hosts.first(where: { $0.frame.contains(center) }) ?? hosts.first { return host }
        }
        return PalettePlacement.screen(for: pointer, in: screens)
    }

    /// Nil without a display.
    static func frame(content: CGSize, anchor: CGRect?, pointer: CGPoint, screens: [PaletteScreen],
                      defaultThickness: CGFloat = NSStatusBar.system.thickness) -> CGRect? {
        guard let screen = screen(anchor: anchor, pointer: pointer, in: screens,
                                  defaultThickness: defaultThickness) else { return nil }
        let size = CGSize(width: panelWidth(content: content.width, on: screen), height: content.height)
        return PalettePlacement.frame(size: size, arrow: anchor, pointer: pointer, screens: [screen],
                                      defaultThickness: defaultThickness)
    }
}

enum OverflowBarKey: Equatable {
    case previous, next, first, last, press, showMenu, close

    static func resolve(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> OverflowBarKey? {
        let held = modifiers.intersection([.command, .control, .option, .shift])
        switch (keyCode, held) {
        case (53, _): return .close
        case (123, []), (48, .shift): return .previous
        case (124, []), (48, []): return .next
        case (115, []): return .first
        case (119, []): return .last
        case (36, []), (76, []), (49, []): return .press
        case (36, .shift), (76, .shift), (49, .shift): return .showMenu
        default: return nil
        }
    }
}

// MARK: - Panel

/// Takes keys without making Hidden Bar the active app.
final class OverflowBarPanel: NSPanel {
    var onKey: ((OverflowBarKey) -> Void)?
    var onResignKey: (() -> Void)?

    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = content
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           let key = OverflowBarKey.resolve(keyCode: event.keyCode, modifiers: event.modifierFlags) {
            onKey?(key)
            return
        }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

// MARK: - Views

/// Turns a plain mouse wheel into sideways scrolling; trackpads already scroll sideways.
private final class OverflowBarScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX), let documentView else {
            super.scrollWheel(with: event)
            return
        }
        let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 16
        let limit = max(documentView.frame.width - contentView.bounds.width, 0)
        let x = min(max(contentView.bounds.minX - step, 0), limit)
        contentView.scroll(to: NSPoint(x: x, y: contentView.bounds.minY))
        reflectScrolledClipView(contentView)
    }
}

final class OverflowBarItemView: NSView {
    static let minWidth: CGFloat = 24
    static let maxHeight: CGFloat = 44

    let id: String
    var onAction: ((OverflowBarAction) -> Void)?
    var isSelected = false { didSet { if isSelected != oldValue { needsDisplay = true } } }
    /// Waiting for the backend's answer.
    var isPending = false { didSet { if isPending != oldValue { needsDisplay = true } } }

    /// The last press did not work.
    var hasFailed = false {
        didSet {
            guard hasFailed != oldValue else { return }
            needsDisplay = true
            describe()
        }
    }

    private(set) var isAvailable = true
    private let imageView = NSImageView()
    private var title = ""
    private var label = ""
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }
    private var isPressed = false { didSet { if isPressed != oldValue { needsDisplay = true } } }
    private var size: NSSize = .zero

    init(item: OverflowBarItem) {
        id = item.id
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        // Large captures shrink to fit, small ones keep their size.
        imageView.imageScaling = .scaleProportionallyDown
        // Only template images take the tint; captures draw as they are.
        imageView.contentTintColor = .labelColor
        imageView.setAccessibilityElement(false)
        addSubview(imageView)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
        update(item)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(_ item: OverflowBarItem) {
        imageView.image = item.image
        title = item.title
        label = item.label
        isAvailable = item.isAvailable
        imageView.alphaValue = isAvailable ? 1 : 0.35
        setAccessibilityEnabled(isAvailable)
        if !isAvailable { hasFailed = false }
        needsDisplay = true
        describe()
        let shrink = min(1, Self.maxHeight / item.image.size.height)
        size = NSSize(width: max(item.image.size.width * shrink, Self.minWidth), height: item.image.size.height * shrink)
        invalidateIntrinsicContentSize()
    }

    var failureText: String { String(format: "%@ can't be opened from here".localized, title) }

    private func describe() {
        let cannotOpen = hasFailed || !isAvailable
        // The reason must not replace the note that the picture is the app's icon.
        let reason = label == title ? failureText : label + "\n" + failureText
        toolTip = cannotOpen ? reason : label
        setAccessibilityLabel(label)
        setAccessibilityHelp(cannotOpen ? failureText : nil)
    }

    override var intrinsicContentSize: NSSize { size }

    override func layout() {
        super.layout()
        imageView.frame = bounds
    }

    override func draw(_ dirtyRect: NSRect) {
        // Like a disabled button, an unavailable item does not light up.
        let alpha: CGFloat = isPending ? 0.22 : !isAvailable ? 0 : isPressed ? 0.22 : isHovered ? 0.12 : 0
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
        if hasFailed {
            NSColor.systemRed.withAlphaComponent(0.3).setFill()
            shape.fill()
        } else if alpha > 0 {
            NSColor.labelColor.withAlphaComponent(alpha).setFill()
            shape.fill()
        }
        if isSelected {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            shape.lineWidth = 2
            shape.stroke()
        }
    }

    // MARK: Mouse

    /// The image must not swallow clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        return super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseDragged(with event: NSEvent) { isPressed = contains(event) }
    override func mouseUp(with event: NSEvent) {
        release(event, event.modifierFlags.contains(.control) ? .showMenu : .press)
    }

    override func rightMouseDown(with event: NSEvent) { isPressed = true }
    override func rightMouseDragged(with event: NSEvent) { isPressed = contains(event) }
    override func rightMouseUp(with event: NSEvent) { release(event, .showMenu) }

    private func contains(_ event: NSEvent) -> Bool {
        return bounds.contains(convert(event.locationInWindow, from: nil))
    }

    /// Like a button: letting go outside cancels.
    private func release(_ event: NSEvent, _ action: OverflowBarAction) {
        guard isPressed else { return }
        isPressed = false
        if contains(event) { onAction?(action) }
    }

    // MARK: Accessibility

    override func isAccessibilityFocused() -> Bool { isSelected }

    override func accessibilityPerformPress() -> Bool {
        guard isAvailable, let onAction else { return false }
        onAction(.press)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard isAvailable, let onAction else { return false }
        onAction(.showMenu)
        return true
    }
}

/// The row of items over the system's popover material. Draws a model and
/// nothing else.
final class OverflowBarContentView: NSView {
    static let inset: CGFloat = 6
    static let spacing: CGFloat = 2
    static let minRowHeight: CGFloat = 24

    var onAction: ((String, OverflowBarAction) -> Void)?

    let scrollView: NSScrollView = OverflowBarScrollView()
    private(set) var itemViews: [OverflowBarItemView] = []
    private let background = NSVisualEffectView()
    private let row = NSView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5

        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        addSubview(background)

        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.verticalScrollElasticity = .none
        scrollView.documentView = row
        addSubview(scrollView)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The size that shows every item without scrolling.
    var preferredSize: NSSize {
        return NSSize(width: rowSize.width + 2 * Self.inset, height: rowSize.height + 2 * Self.inset)
    }

    private var rowSize: NSSize {
        let sizes = itemViews.map(\.intrinsicContentSize)
        let gaps = CGFloat(max(sizes.count - 1, 0)) * Self.spacing
        return NSSize(width: sizes.reduce(gaps) { $0 + $1.width },
                      height: max(sizes.map(\.height).max() ?? 0, Self.minRowHeight))
    }

    func apply(_ model: OverflowBarModel) {
        // Keep the views of items that stay, so a refresh does not cut off a click.
        let old = Dictionary(uniqueKeysWithValues: itemViews.map { ($0.id, $0) })
        itemViews = model.items.map { item in
            if let view = old[item.id] {
                view.update(item)
                return view
            }
            let view = OverflowBarItemView(item: item)
            view.translatesAutoresizingMaskIntoConstraints = true
            view.onAction = { [weak self] in self?.onAction?(item.id, $0) }
            row.addSubview(view)
            return view
        }
        let kept = Set(itemViews.map(\.id))
        for (id, view) in old where !kept.contains(id) { view.removeFromSuperview() }
        setAccessibilityLabel(model.accessibilityLabel)
        row.setAccessibilityChildren(itemViews)
        needsLayout = true
    }

    /// Menu bar items have a physical order, so this row does not mirror in
    /// right-to-left languages.
    override func layout() {
        super.layout()
        background.frame = bounds
        scrollView.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        let size = rowSize
        row.setFrameSize(size)
        var x: CGFloat = 0
        for view in itemViews {
            view.frame = NSRect(x: x, y: 0, width: view.intrinsicContentSize.width, height: size.height)
            x += view.frame.width + Self.spacing
        }
    }

    func select(_ id: String?) {
        for view in itemViews {
            view.isSelected = view.id == id
            guard view.isSelected else { continue }
            view.scrollToVisible(view.bounds)
            NSAccessibility.post(element: view, notification: .focusedUIElementChanged)
        }
    }

    func setPending(_ id: String?) {
        itemViews.forEach { $0.isPending = $0.id == id }
    }

    /// Marks the item and reads the failure out; nil clears the mark.
    func setFailed(_ id: String?) {
        for view in itemViews {
            view.hasFailed = view.id == id && view.isAvailable
        }
        if let id { announceFailure(id) }
    }

    /// Reads out that the item can't be opened.
    func announceFailure(_ id: String) {
        guard let view = itemViews.first(where: { $0.id == id }) else { return }
        NSAccessibility.post(element: view.window ?? view, notification: .announcementRequested,
                             userInfo: [.announcement: view.failureText,
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.borderColor = NSColor.separatorColor.cgColor
    }
}

// MARK: - Controller

/// Shows one panel at a time. Main thread only.
final class OverflowBarController {
    private let host: OverflowBarHost
    private let screens: () -> [PaletteScreen]
    private let pointer: () -> CGPoint
    private let notifications: NotificationCenter
    private let workspaceNotifications: NotificationCenter
    // Tests build and read the panel but never put a window on the screen.
    private let ordersPanelFront: Bool
    private let activationTimeout: TimeInterval
    private let alert: () -> Void
    private let startsSelected: () -> Bool

    private(set) var panel: OverflowBarPanel?
    private(set) var contentView: OverflowBarContentView?
    private(set) var selectedID: String?
    private(set) var pendingID: String?
    /// Marks the newest activation, so a late answer to an older one is dropped.
    private var activation = 0
    private var timeout: DispatchWorkItem?
    /// A dismissal that arrived while a press was under way. Opening the real
    /// menu can itself take key, click or switch Space, so it waits for the answer.
    private var deferredDismissal: OverflowBarDismissReason?
    private var model: OverflowBarModel?
    private var eventMonitors: [Any] = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(host: OverflowBarHost,
         screens: @escaping () -> [PaletteScreen] = OverflowBarController.liveScreens,
         pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
         notifications: NotificationCenter = .default,
         workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter,
         ordersPanelFront: Bool = true,
         activationTimeout: TimeInterval = 3,
         alert: @escaping () -> Void = { NSSound.beep() },
         startsSelected: @escaping () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }) {
        self.host = host
        self.screens = screens
        self.pointer = pointer
        self.notifications = notifications
        self.workspaceNotifications = workspaceNotifications
        self.ordersPanelFront = ordersPanelFront
        self.activationTimeout = activationTimeout
        self.alert = alert
        self.startsSelected = startsSelected
    }

    deinit {
        tearDown()
    }

    static func liveScreens() -> [PaletteScreen] {
        return NSScreen.screens.map {
            PaletteScreen(frame: $0.frame, visibleFrame: $0.visibleFrame, safeAreaTop: $0.safeAreaInsets.top)
        }
    }

    var isVisible: Bool { panel != nil }

    // MARK: Showing

    func toggle(_ model: OverflowBarModel) {
        if isVisible { dismiss() } else { show(model) }
    }

    /// False when there is nothing to show or no display to show it on.
    @discardableResult
    func show(_ model: OverflowBarModel) -> Bool {
        dismiss()
        guard !model.items.isEmpty else { return false }
        let content = OverflowBarContentView()
        content.apply(model)
        guard let frame = frame(for: content) else { return false }
        content.onAction = { [weak self] in self?.activate($0, $1) }
        let panel = OverflowBarPanel(content: content)
        panel.onKey = { [weak self] in self?.perform($0) }
        panel.onResignKey = { [weak self] in self?.dismissUnlessPressing(.lostFocus) }
        self.panel = panel
        self.model = model
        contentView = content
        style(panel, model)
        place(panel, content, frame)
        if ordersPanelFront {
            panel.makeKeyAndOrderFront(nil)
            content.scrollView.flashScrollers()
            watchMouse()
        }
        watchSystem()
        // The panel takes the keyboard a moment after the click or shortcut, so a
        // Space typed on into another app must not press an item: an arrow key or
        // Tab selects first. VoiceOver needs an item to land on right away.
        if startsSelected(), let first = model.initialID { select(first) }
        return true
    }

    /// Redraws an open panel, keeping selection and scroll position. Does nothing when closed.
    func update(_ model: OverflowBarModel) {
        guard let panel, let contentView else { return }
        guard !model.items.isEmpty else { return dismiss(.noItems) }
        self.model = model
        contentView.apply(model)
        guard let frame = frame(for: contentView) else { return dismiss(.displaysChanged) }
        let ids = Set(model.items.map(\.id))
        style(panel, model)
        place(panel, contentView, frame)
        if let selectedID, !ids.contains(selectedID), let first = model.initialID { select(first) }
        // The backend may drop the item it is pressing; its answer still counts.
    }

    func dismiss() {
        dismiss(.requested)
    }

    private func dismiss(_ reason: OverflowBarDismissReason) {
        guard isVisible else { return }
        tearDown()
        host.didDismiss(reason)
    }

    private func dismissUnlessPressing(_ reason: OverflowBarDismissReason) {
        guard pendingID != nil else { return dismiss(reason) }
        deferredDismissal = deferredDismissal ?? reason
    }

    private func tearDown() {
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors = []
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        let closing = panel
        panel = nil
        contentView = nil
        model = nil
        selectedID = nil
        clearPending()
        deferredDismissal = nil
        // Detach first: ordering out resigns key, which would call back in.
        closing?.onResignKey = nil
        closing?.onKey = nil
        if ordersPanelFront { closing?.orderOut(nil) }
    }

    private func style(_ panel: OverflowBarPanel, _ model: OverflowBarModel) {
        panel.appearance = model.appearance
        panel.title = model.accessibilityLabel
    }

    private func frame(for content: OverflowBarContentView) -> CGRect? {
        return OverflowBarLayout.frame(content: content.preferredSize, anchor: host.anchorFrame(),
                                       pointer: pointer(), screens: screens())
    }

    private func place(_ panel: OverflowBarPanel, _ content: OverflowBarContentView, _ frame: CGRect) {
        panel.setFrame(frame, display: false)
        content.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
    }

    // MARK: Dismissal

    /// Losing key covers clicks in ordinary windows. The menu bar, the desktop
    /// and other panels may not take key, so mouse downs are watched as well.
    /// Watching the mouse needs no permission.
    private func watchMouse() {
        let downs: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: downs, handler: { [weak self] _ in
            self?.mouseDown(at: NSEvent.mouseLocation, inPanel: false)
        }) { eventMonitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: downs, handler: { [weak self] event in
            self?.mouseDown(at: NSEvent.mouseLocation, inPanel: event.window === self?.panel)
            return event
        }) { eventMonitors.append(monitor) }
    }

    private func watchSystem() {
        observe(workspaceNotifications, NSWorkspace.activeSpaceDidChangeNotification) { $0.dismissUnlessPressing(.spaceChanged) }
        observe(notifications, NSApplication.didChangeScreenParametersNotification) { $0.dismiss(.displaysChanged) }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            observe(workspaceNotifications, name) { $0.dismiss(.sleep) }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ react: @escaping (OverflowBarController) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self { react(self) }
        }))
    }

    func mouseDown(at point: CGPoint, inPanel: Bool) {
        guard !inPanel, host.anchorFrame()?.contains(point) != true else { return }
        dismissUnlessPressing(.outsideClick)
    }

    // MARK: Input

    func perform(_ key: OverflowBarKey) {
        guard let items = model?.items, !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedID }
        if current == nil, key == .previous || key == .next, let first = model?.initialID { return select(first) }
        switch key {
        case .close: dismiss(.escape)
        case .previous: select(items[max((current ?? 0) - 1, 0)].id)
        case .next: select(items[min((current ?? 0) + 1, items.count - 1)].id)
        case .first: select(items[0].id)
        case .last: select(items[items.count - 1].id)
        case .press: if let selectedID { activate(selectedID, .press) }
        case .showMenu: if let selectedID { activate(selectedID, .showMenu) }
        }
    }

    private func select(_ id: String) {
        selectedID = id
        contentView?.select(id)
    }

    /// Hands the press to the backend and waits for its answer; one at a time.
    private func activate(_ id: String, _ action: OverflowBarAction) {
        guard isVisible, pendingID == nil else { return }
        select(id)
        contentView?.setFailed(nil)
        guard model?.items.first(where: { $0.id == id })?.isAvailable == true else {
            alert()
            contentView?.announceFailure(id)
            return
        }
        pendingID = id
        contentView?.setPending(id)
        activation += 1
        let current = activation
        let timeout = DispatchWorkItem { [weak self] in self?.finish(current, .rejected) }
        self.timeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + activationTimeout, execute: timeout)
        host.activate(id, action) { [weak self] in self?.finish(current, $0) }
    }

    private func finish(_ finished: Int, _ result: OverflowBarActivationResult) {
        guard activation == finished, let id = pendingID else { return }
        clearPending()
        switch result {
        case .accepted:
            dismiss(.activated)
        case .rejected:
            alert()
            contentView?.setFailed(id)
            // The user may have moved on while it was pending.
            if let deferredDismissal { dismiss(deferredDismissal) }
        }
    }

    private func clearPending() {
        timeout?.cancel()
        timeout = nil
        pendingID = nil
        contentView?.setPending(nil)
    }
}
