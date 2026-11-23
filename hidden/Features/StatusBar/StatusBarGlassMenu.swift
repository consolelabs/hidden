//
//  StatusBarGlassMenu.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

/// One row in the arrow's right-click menu.
struct StatusBarMenuEntry {
    enum Kind {
        case action(() -> Void)
        case separator
    }

    var title: String = ""
    var shortcut: String = ""
    var kind: Kind = .separator

    static func action(_ title: String, shortcut: String = "", run: @escaping () -> Void) -> StatusBarMenuEntry {
        StatusBarMenuEntry(title: title, shortcut: shortcut, kind: .action(run))
    }

    static var separator: StatusBarMenuEntry { StatusBarMenuEntry() }
}

/// Liquid Glass menu anchored under a status-item button (centered on the icon).
final class StatusBarGlassMenuController {
    private var panel: NSPanel?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var keyMonitor: Any?
    private var onOpenChange: ((Bool) -> Void)?
    /// When true, an outside click at that screen point is left to the caller
    /// (status-item right-click toggles the menu instead of dismiss-then-reopen).
    private var shouldIgnoreDismissAt: ((CGPoint) -> Bool)?
    /// Bumped on every show/close so a deferred dismiss-arm from an older open is dropped.
    private var dismissArmToken = 0

    var isShown: Bool { panel != nil }

    /// - Parameter onOpenChange: called with `true` when shown, `false` when dismissed
    ///   (feeds `isShowingOwnMenu` so reveal/auto-collapse stay quiet).
    /// - Parameter shouldIgnoreDismissAt: screen points the status item owns for toggle.
    func show(entries: [StatusBarMenuEntry],
              from button: NSStatusBarButton,
              shouldIgnoreDismissAt: ((CGPoint) -> Bool)? = nil,
              onOpenChange: @escaping (Bool) -> Void) {
        close()
        self.onOpenChange = onOpenChange
        self.shouldIgnoreDismissAt = shouldIgnoreDismissAt

        let content = StatusBarGlassMenuView(entries: entries) { [weak self] in
            self?.close()
        }
        let size = content.fittingSize
        let host = NSView(frame: NSRect(origin: .zero, size: size))
        host.wantsLayer = true
        let glass = SettingsGlass.make(cornerRadius: 14, interactive: true)
        // Pin content to a fixed size so NSGlassEffectView cannot shrink-wrap
        // each row to its title width and center it inside the panel.
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: size.width),
            content.heightAnchor.constraint(equalToConstant: size.height),
        ])
        SettingsGlass.install(glass, in: host, content: content)
        host.setFrameSize(size)

        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.setContentSize(size)

        guard let frame = Self.frame(size: size, under: button) else { return }
        panel.setFrame(frame, display: true)
        panel.orderFront(nil)
        self.panel = panel
        onOpenChange(true)
        // Opening click is outside the panel (status item). Arm dismiss only
        // after every button is up, plus one quiet beat — otherwise the same
        // press flashes the menu open and closed.
        armDismissMonitors()
    }

    func close() {
        dismissArmToken += 1
        removeDismissMonitors()
        shouldIgnoreDismissAt = nil
        if let panel {
            panel.orderOut(nil)
            self.panel = nil
            onOpenChange?(false)
            onOpenChange = nil
        }
    }

    /// Centered under the status button, just below the menu bar strip.
    static func frame(size: CGSize, under button: NSStatusBarButton,
                      screens: [NSScreen] = NSScreen.screens) -> CGRect? {
        guard let window = button.window else { return nil }
        let buttonInWindow = button.convert(button.bounds, to: nil)
        let buttonOnScreen = window.convertToScreen(buttonInWindow)
        let screen = screens.first { $0.frame.intersects(buttonOnScreen) } ?? screens.first
        let area = screen?.visibleFrame ?? .zero
        let gap: CGFloat = 6
        let minX = area.minX + 8
        let maxX = max(area.maxX - 8 - size.width, minX)
        let x = min(max(buttonOnScreen.midX - size.width / 2, minX), maxX)
        let y = min(buttonOnScreen.minY - gap - size.height, area.maxY - gap - size.height)
        return CGRect(x: x, y: max(y, area.minY + 8), width: size.width, height: size.height)
    }

    static func shortcutLabel(_ shortcut: GlobalKeybindPreferences?) -> String {
        guard let shortcut, let key = shortcut.characters?.lowercased(), key.count == 1 else { return "" }
        var parts: [String] = []
        if shortcut.control { parts.append("⌃") }
        if shortcut.option { parts.append("⌥") }
        if shortcut.shift { parts.append("⇧") }
        if shortcut.command { parts.append("⌘") }
        parts.append(key.uppercased())
        return parts.joined()
    }

    private func armDismissMonitors() {
        dismissArmToken += 1
        let token = dismissArmToken
        func poll() {
            guard token == dismissArmToken, panel != nil else { return }
            if NSEvent.pressedMouseButtons != 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: poll)
                return
            }
            // Quiet beat after mouse-up so the opening event cannot hit new monitors.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, token == self.dismissArmToken, self.panel != nil else { return }
                self.installDismissMonitors()
            }
        }
        DispatchQueue.main.async(execute: poll)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        let dismissIfOutside: (NSEvent) -> Void = { [weak self] event in
            guard let self, let panel = self.panel else { return }
            let screenPoint = event.window.map { $0.convertPoint(toScreen: event.locationInWindow) }
                ?? NSEvent.mouseLocation
            if self.shouldIgnoreDismissAt?(screenPoint) == true { return }
            if !panel.frame.contains(screenPoint) {
                self.close()
            }
        }
        // Global for clicks in other apps (LSUIElement); local for our own windows.
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            dismissIfOutside(event)
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            dismissIfOutside(event)
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.close()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        globalMouseMonitor.map(NSEvent.removeMonitor)
        localMouseMonitor.map(NSEvent.removeMonitor)
        keyMonitor.map(NSEvent.removeMonitor)
        globalMouseMonitor = nil
        localMouseMonitor = nil
        keyMonitor = nil
    }
}

// MARK: - View

private final class StatusBarGlassMenuView: NSView {
    private let stack = NSStackView()
    private let onDismiss: () -> Void
    private let minWidth: CGFloat = 220
    private let edge = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)

    init(entries: [StatusBarMenuEntry], onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        stack.orientation = .vertical
        // Leading + explicit widths: `.width` alone left short rows at their
        // intrinsic size, so titles looked centered and hover didn't span.
        stack.alignment = .leading
        stack.distribution = .fill
        stack.spacing = 2
        stack.edgeInsets = edge
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            widthAnchor.constraint(equalToConstant: minWidth),
        ])

        for entry in entries {
            switch entry.kind {
            case .separator:
                let line = NSBox()
                line.boxType = .separator
                line.translatesAutoresizingMaskIntoConstraints = false
                line.heightAnchor.constraint(equalToConstant: 1).isActive = true
                addFullWidth(padded(line, horizontal: 8, vertical: 4))
            case .action(let run):
                addFullWidth(row(title: entry.title, shortcut: entry.shortcut, run: run))
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var fittingSize: NSSize {
        layoutSubtreeIfNeeded()
        return NSSize(width: minWidth, height: stack.fittingSize.height)
    }

    private func addFullWidth(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor,
                                    constant: -(edge.left + edge.right)).isActive = true
    }

    private func row(title: String, shortcut: String, run: @escaping () -> Void) -> NSView {
        let row = StatusBarGlassMenuRow(title: title, shortcut: shortcut)
        row.run = { [onDismiss] in
            run()
            onDismiss()
        }
        return row
    }

    private func padded(_ view: NSView, horizontal: CGFloat, vertical: CGFloat) -> NSView {
        let wrap = NSView()
        wrap.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: wrap.topAnchor, constant: vertical),
            view.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -vertical),
            view.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: horizontal),
            view.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -horizontal),
        ])
        return wrap
    }
}

private final class StatusBarGlassMenuRow: NSView {
    var run: (() -> Void)?
    private var highlighted = false
    private let titleLabel = NSTextField(labelWithString: "")
    private let shortcutLabel = NSTextField(labelWithString: "")

    init(title: String, shortcut: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        heightAnchor.constraint(equalToConstant: 28).isActive = true

        titleLabel.stringValue = title
        titleLabel.font = AppFont.font(ofSize: 13)
        titleLabel.textColor = .labelColor
        titleLabel.alignment = .left
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(titleLabel)

        shortcutLabel.stringValue = shortcut
        shortcutLabel.font = AppFont.font(ofSize: 12)
        shortcutLabel.textColor = .secondaryLabelColor
        shortcutLabel.alignment = .right
        shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
        shortcutLabel.setContentHuggingPriority(.required, for: .horizontal)
        shortcutLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        shortcutLabel.isHidden = shortcut.isEmpty
        addSubview(shortcutLabel)

        // Title flush left; shortcut flush right; row always spans the menu.
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            shortcutLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            shortcutLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: shortcutLabel.leadingAnchor, constant: -12),
        ])
        if shortcut.isEmpty {
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12).isActive = true
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: 28)
    }

    override func draw(_ dirtyRect: NSRect) {
        if highlighted {
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 0), xRadius: 8, yRadius: 8).fill()
        }
        super.draw(dirtyRect)
    }

    override func mouseDown(with event: NSEvent) {
        highlighted = true
        needsDisplay = true
        var up: NSEvent?
        while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if next.type == .leftMouseUp {
                up = next
                break
            }
        }
        highlighted = false
        needsDisplay = true
        if let up, bounds.contains(convert(up.locationInWindow, from: nil)) {
            run?()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        highlighted = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        highlighted = false
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
}
