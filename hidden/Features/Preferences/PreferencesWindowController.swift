//
//  PreferencesWindowController.swift
//  Hidden Bar
//
//  Created by Phuc Le Dien on 2/22/19.
//  Copyright © 2019 Console Labs. All rights reserved.
//

import Cocoa

/// Whether the notch overflow feature (menu of icons behind the notch) applies.
/// macOS 27 never puts an icon behind the notch, it moves them into its own «
/// button, so there is never anything to list there.
enum NotchOverflowSupport {
    static func isAvailable(osMajorVersion: Int, hasNotch: Bool) -> Bool {
        hasNotch && osMajorVersion < 27
    }

    static var isAvailableNow: Bool {
        isAvailable(osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
                    hasNotch: NotchOverflowController.hasNotch)
    }
}

/// What the Settings window needs to know about the running app. The live
/// value comes from the build flags and the real checks; a snapshot or a test
/// can fix any part of it.
struct SettingsContext {
    var build: SettingsBuild = .current
    var osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    var hasNotch: Bool = NotchOverflowController.hasNotch
    var statusOverride: SettingsStatus?
    /// Draw the preview with this always-hidden state instead of the stored one.
    var previewAlwaysHidden: Bool?
    var menuBarAppsAvailable: Bool = MenuBarAppsPane.makeViewController != nil
    /// Snapshots and tests read the find shortcut from here instead of the real preferences.
    var shortcutFixtureDefaults: UserDefaults?

    static var live: SettingsContext { SettingsContext() }

    var showsNotchOverflow: Bool { NotchOverflowSupport.isAvailable(osMajorVersion: osMajorVersion, hasNotch: hasNotch) }

    var usesNativeEngine: Bool { build.usesNativeEngine(osMajorVersion: osMajorVersion) }

    var visibleTabs: [SettingsTab] {
        SettingsTab.visibleTabs(build: build, osMajorVersion: osMajorVersion, menuBarAppsAvailable: menuBarAppsAvailable)
    }

    var status: SettingsStatus {
        statusOverride ?? SettingsStatus.resolve(build: build, osMajorVersion: osMajorVersion,
                                                 runsFromApplicationsFolder: MenuBarEngineFactory.runsFromApplicationsFolder(),
                                                 accessibilityMissing: AccessibilityPermission.shared.isMissing,
                                                 hidingBlockedByOS: NativeVisibilityEngine.hidingBlockedByOS)
    }
}

final class SettingsWindow: NSWindow {
    #if DEBUG
    /// Snapshots draw the window as the active one without making it key.
    var drawsAsKey = false
    override var isKeyWindow: Bool { drawsAsKey || super.isKeyWindow }
    override var isMainWindow: Bool { drawsAsKey || super.isMainWindow }
    #endif
}

/// The slot for the Icons pane. The pinned sections feature (beta)
/// sets this at launch; until then the tab does not exist.
enum MenuBarAppsPane {
    static var makeViewController: (() -> NSViewController)?
}

/// Settings: a tab control at the top swaps the panes below it.
class PreferencesWindowController: NSWindowController {

    private static var sharedInstance: PreferencesWindowController?

    static let shared: PreferencesWindowController = {
        let controller = PreferencesWindowController(context: .live)
        sharedInstance = controller
        return controller
    }()

    // Checking auto-hide must not build a window the user has never opened.
    static var isVisible: Bool {
        guard let controller = sharedInstance, controller.isWindowLoaded else { return false }
        return controller.window?.isVisible ?? false
    }

    let context: SettingsContext
    let tabs: [SettingsTab]
    private(set) var selectedTab: SettingsTab = .general
    private var panes: [SettingsTab: NSViewController] = [:]
    /// Bumps on every `select` so a deferred Icons install is dropped if the
    /// user already picked another tab.
    private var paneInstallGeneration = 0
    private let paneLoading = SettingsPaneLoadingView()
    /// Text-only tabs in a glass pill, level with the traffic lights.
    let tabControl = SettingsTabSegmentedControl()
    private let tabPill = SettingsGlassPillView()
    private let paneHost = NSView()
    private var paneHeight: NSLayoutConstraint?
    static let tabBarHeight: CGFloat = 48
    /// The tallest the window gets. A pane that needs more scrolls inside it, in
    /// `paneScroll`, so the window still fits a laptop screen.
    static let maxWindowHeight: CGFloat = 720
    /// Holds a pane taller than the window allows; empty otherwise.
    let paneScroll = NSScrollView()
    private let paneScrollContent = TopLeftPaneContent()

    /// The pane on screen.
    var currentPane: NSViewController { pane(selectedTab) }

    init(context: SettingsContext) {
        self.context = context
        self.tabs = context.visibleTabs
        let width = SettingsMetrics.contentWidth + 2 * SettingsMetrics.sideInset
        let window = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400),
                                    styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                    backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isOpaque = false
        window.backgroundColor = .clear
        super.init(window: window)

        tabControl.segmentCount = tabs.count
        for (index, tab) in tabs.enumerated() {
            tabControl.setLabel(tab.titleKey.localized, forSegment: index)
        }
        tabControl.trackingMode = .selectOne
        tabControl.segmentStyle = .rounded
        // Drop NSSegmentedControl's own gray bezel. The glass pill is the only fill.
        let tabLabels = tabs.map(\.titleKey.localized)
        let tabCell = SettingsTabSegmentedCell(segmentCount: tabs.count, labels: tabLabels)
        tabControl.cell = tabCell
        tabControl.font = AppFont.font(ofSize: NSFont.systemFontSize)
        tabCell.applyWidths(to: tabControl)
        // Full Keyboard Access draws a default focus ring from label-sized
        // segments; that ring sits beside our selection pill. The pill already
        // marks the selection (⌘1 to ⌘5 still switch tabs).
        tabControl.focusRingType = .none
        tabControl.identifier = NSUserInterfaceItemIdentifier("settingsTabs")
        tabControl.target = self
        tabControl.action = #selector(tabClicked(_:))

        // Merge nearby glass cards/tabs into one Liquid Glass pass.
        let container = NSGlassEffectContainerView(frame: NSRect(x: 0, y: 0, width: width, height: 400))
        container.spacing = SettingsMetrics.sectionSpacing
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        container.contentView = root

        // Soft blur behind the form; cards/tabs are sibling NSGlassEffectViews above it.
        let ambient = NSVisualEffectView()
        ambient.translatesAutoresizingMaskIntoConstraints = false
        ambient.material = .underWindowBackground
        ambient.blendingMode = .behindWindow
        ambient.state = .active

        tabControl.translatesAutoresizingMaskIntoConstraints = false
        tabPill.translatesAutoresizingMaskIntoConstraints = false
        paneHost.translatesAutoresizingMaskIntoConstraints = false
        tabPill.embed(tabControl)
        root.addSubview(ambient)
        root.addSubview(tabPill)
        root.addSubview(paneHost)
        let height = paneHost.heightAnchor.constraint(equalToConstant: 300)
        paneHeight = height
        NSLayoutConstraint.activate([
            ambient.topAnchor.constraint(equalTo: root.topAnchor),
            ambient.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            ambient.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            ambient.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            tabPill.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            tabPill.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            paneHost.topAnchor.constraint(equalTo: root.topAnchor, constant: Self.tabBarHeight),
            paneHost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            paneHost.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            paneHost.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: width),
            height,
        ])
        window.contentView = container
        select(.general, animate: false)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func pane(_ tab: SettingsTab) -> NSViewController {
        if let pane = panes[tab] { return pane }
        let pane: NSViewController
        switch tab {
        case .general: pane = PreferencesViewController(context: context)
        case .menuBarApps: pane = MenuBarAppsPane.makeViewController?() ?? NSViewController(nibName: nil, bundle: nil)
        case .appearance: pane = AppearanceSettingsViewController(context: context)
        case .advanced: pane = AdvancedSettingsViewController(context: context)
        case .about: pane = AboutViewController(context: context)
        }
        panes[tab] = pane
        return pane
    }

    func select(_ tab: SettingsTab, animate: Bool = false) {
        guard let index = tabs.firstIndex(of: tab), let window else { return }
        let switching = tab != selectedTab
        let previous = panes[selectedTab]
        selectedTab = tab
        let controller = pane(tab)
        tabControl.selectedSegment = index
        // Hidden in the titlebar, but still the window's name in the Window menu and to VoiceOver.
        window.title = tab.titleKey.localized
        let alreadyShowing = controller.isViewLoaded && controller.view.superview != nil
        guard switching || !alreadyShowing else { return }

        paneInstallGeneration += 1
        let generation = paneInstallGeneration

        // Clear the previous pane now so the tab pill can paint before Icons
        // builds its rows (icon loads are 10 to 20 ms each on first visit).
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            if previous?.isViewLoaded == true {
                previous?.view.removeFromSuperview()
            }
            hidePaneLoading()
            detachPaneScroll()
        }

        let install = { [weak self] in
            guard let self,
                  self.paneInstallGeneration == generation,
                  self.selectedTab == tab else { return }
            self.installPane(controller, animate: animate)
        }
        // Visible window + first load: defer so mouse-down returns and the
        // selection pill redraws. Snapshots / unit tests keep the window hidden
        // and stay synchronous.
        if !controller.isViewLoaded, window.isVisible {
            showPaneLoading()
            DispatchQueue.main.async(execute: install)
        } else {
            install()
        }
    }

    private func showPaneLoading() {
        paneLoading.translatesAutoresizingMaskIntoConstraints = false
        paneLoading.start()
        if paneLoading.superview !== paneHost {
            paneHost.addSubview(paneLoading)
            NSLayoutConstraint.activate([
                paneLoading.centerXAnchor.constraint(equalTo: paneHost.centerXAnchor),
                paneLoading.centerYAnchor.constraint(equalTo: paneHost.centerYAnchor),
                paneLoading.leadingAnchor.constraint(greaterThanOrEqualTo: paneHost.leadingAnchor, constant: SettingsMetrics.sideInset),
                paneLoading.trailingAnchor.constraint(lessThanOrEqualTo: paneHost.trailingAnchor, constant: -SettingsMetrics.sideInset),
            ])
        }
        // Keep the previous pane height so the window does not jump while loading.
        if paneHeight?.constant ?? 0 < 120 {
            paneHeight?.constant = 180
        }
    }

    private func hidePaneLoading() {
        paneLoading.stop()
        paneLoading.removeFromSuperview()
    }

    /// Puts `controller` in `paneHost`, sizes the window to it, and turns on
    /// scrolling when the pane is taller than the cap.
    private func installPane(_ controller: NSViewController, animate: Bool) {
        guard let window else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            hidePaneLoading()
            // Fill captions before measuring so long locales get a tall enough window.
            (controller as? SettingsPaneController)?.refreshAll()
            controller.view.removeFromSuperview()
            detachPaneScroll()
            controller.view.translatesAutoresizingMaskIntoConstraints = false
            // Size after the pane is in the hierarchy at the real content width;
            // fittingSize before install was wrong and ran layout twice.
            paneHost.addSubview(controller.view)
            NSLayoutConstraint.activate([
                controller.view.topAnchor.constraint(equalTo: paneHost.topAnchor),
                controller.view.leadingAnchor.constraint(equalTo: paneHost.leadingAnchor),
                controller.view.trailingAnchor.constraint(equalTo: paneHost.trailingAnchor),
            ])
            paneHost.layoutSubtreeIfNeeded()
            let fitting = controller.view.fittingSize
            let maxPane = Self.maxWindowHeight - Self.tabBarHeight
            let scrolls = fitting.height > maxPane
            let paneH = scrolls ? maxPane : fitting.height
            if scrolls {
                controller.view.removeFromSuperview()
                let host = attachPaneScroll(for: controller.view)
                paneHost.addSubview(host)
                host.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    host.topAnchor.constraint(equalTo: paneHost.topAnchor),
                    host.leadingAnchor.constraint(equalTo: paneHost.leadingAnchor),
                    host.trailingAnchor.constraint(equalTo: paneHost.trailingAnchor),
                    host.bottomAnchor.constraint(equalTo: paneHost.bottomAnchor),
                ])
            }
            paneHeight?.constant = paneH
            let contentSize = NSSize(width: window.frame.width, height: Self.tabBarHeight + paneH)
            let frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: contentSize))
            var newFrame = window.frame
            newFrame.origin.y += newFrame.height - frame.height
            newFrame.size = frame.size
            window.setFrame(newFrame, display: true, animate: animate && window.isVisible)
        }
    }

    /// Puts `pane` in a vertical scroll view the width of the window, pinned to
    /// the top, and returns the scroll view.
    private func attachPaneScroll(for pane: NSView) -> NSView {
        paneScroll.hasVerticalScroller = true
        paneScroll.hasHorizontalScroller = false
        paneScroll.autohidesScrollers = true
        paneScroll.scrollerStyle = .overlay
        paneScroll.drawsBackground = false
        paneScroll.borderType = .noBorder
        paneScroll.documentView = paneScrollContent
        paneScrollContent.translatesAutoresizingMaskIntoConstraints = false
        pane.translatesAutoresizingMaskIntoConstraints = false
        paneScrollContent.addSubview(pane)
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo: paneScrollContent.topAnchor),
            pane.bottomAnchor.constraint(equalTo: paneScrollContent.bottomAnchor),
            pane.leadingAnchor.constraint(equalTo: paneScrollContent.leadingAnchor),
            pane.trailingAnchor.constraint(equalTo: paneScrollContent.trailingAnchor),
            paneScrollContent.topAnchor.constraint(equalTo: paneScroll.contentView.topAnchor),
            paneScrollContent.leadingAnchor.constraint(equalTo: paneScroll.contentView.leadingAnchor),
            paneScrollContent.trailingAnchor.constraint(equalTo: paneScroll.contentView.trailingAnchor),
        ])
        paneScroll.contentView.scroll(to: .zero)
        return paneScroll
    }

    private func detachPaneScroll() {
        paneScroll.removeFromSuperview()
        paneScroll.documentView = nil
    }

    @objc private func tabClicked(_ sender: NSSegmentedControl) {
        guard tabs.indices.contains(sender.selectedSegment) else { return }
        select(tabs[sender.selectedSegment])
    }

    // MARK: Keys

    // Cmd+W closes the prefs window. The main menu has no File > Close item, so
    // the key equivalent falls through to the responder chain. While a shortcut
    // recorder is listening it keeps the event, so the user can still bind
    // Cmd+W as a global hotkey.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let listening = ShortcutRecorderRow.isRecording
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // Cmd+1...Cmd+5 pick a tab, as in other settings windows.
        if !listening, mods == .command, let digit = event.charactersIgnoringModifiers.flatMap(Int.init),
           tabs.indices.contains(digit - 1) {
            select(tabs[digit - 1])
            return true
        }
        if !listening,
           mods.isSubset(of: [.command, .shift]),
           mods.contains(.command),
           event.charactersIgnoringModifiers == "w" {
            window?.performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// A view whose origin is at the top left, so a scrolled pane starts at its top.
class TopLeftPaneContent: NSView {
    override var isFlipped: Bool { true }
}

/// Interactive Liquid Glass capsule behind the Settings tab control.
final class SettingsGlassPillView: NSView {
    private let glass = SettingsGlass.make(cornerRadius: SettingsMetrics.tabPillRadius, interactive: true)
    private let content = NSView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        SettingsGlass.install(glass, in: self, content: content)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func embed(_ control: NSView) {
        control.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(control)
        NSLayoutConstraint.activate([
            control.topAnchor.constraint(equalTo: content.topAnchor, constant: 4),
            control.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -4),
            control.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 4),
            control.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -4),
            control.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),
        ])
    }
}

/// Spinner + label shown while a deferred Settings pane (Icons) builds its rows.
final class SettingsPaneLoadingView: NSView {
    private let spinner = NSProgressIndicator()
    private let label = NSTextField(labelWithString: "Loading…".localized)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.translatesAutoresizingMaskIntoConstraints = false
        label.font = AppFont.font(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Loading…".localized)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func start() {
        label.stringValue = "Loading…".localized
        setAccessibilityLabel(label.stringValue)
        spinner.startAnimation(nil)
    }

    func stop() {
        spinner.stopAnimation(nil)
    }
}

/// Switches the selected tab on mouse-down instead of mouse-up, so the pane
/// starts loading as soon as the finger lands. Waiting for release felt laggy.
final class SettingsTabSegmentedControl: NSSegmentedControl {
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        let font = self.font ?? AppFont.font(ofSize: NSFont.systemFontSize)
        guard let cell = cell as? SettingsTabSegmentedCell,
              let index = cell.segmentIndex(at: point, in: bounds, font: font) else { return }
        selectedSegment = index
        sendAction(action, to: target)
        // Drain the rest of the click; we never call super, so mouse-up would
        // otherwise linger and AppKit would not send the action twice anyway.
        while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged],
                                           until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { break }
        }
    }
}

/// Segmented tabs without AppKit's gray rounded fill: selection + labels only,
/// so the surrounding `SettingsGlassPillView` reads as a single glass surface.
final class SettingsTabSegmentedCell: NSSegmentedCell {
    private let tabLabels: [String]
    /// Horizontal padding inside each tab (text → pill / segment edge).
    private let labelPadX: CGFloat = 14
    private let pillInsetY: CGFloat = 2
    private let pillRadius: CGFloat = 8

    init(segmentCount: Int, labels: [String]) {
        self.tabLabels = labels
        super.init()
        self.segmentCount = segmentCount
        trackingMode = .selectOne
        for (index, label) in labels.enumerated() where index < segmentCount {
            setLabel(label, forSegment: index)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        let count = segmentCount
        guard count > 0 else { return }
        let font = (controlView as? NSControl)?.font ?? AppFont.font(ofSize: NSFont.systemFontSize)
        let frames = segmentFrames(in: cellFrame, font: font)
        for index in 0..<count {
            let frame = frames[index]
            let selected = index == selectedSegment
            let title = (index < tabLabels.count ? tabLabels[index] : label(forSegment: index)) ?? ""
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: selected ? NSColor.white : NSColor.labelColor,
            ]
            let size = title.size(withAttributes: attrs)
            if selected {
                // Pill hugs the label with comfortable padding, not the full
                // equal-width column (that crushed "Appearance" against the edge).
                let pillWidth = max(frame.width - 4, size.width + 2 * labelPadX)
                let pill = CGRect(x: frame.midX - pillWidth / 2,
                                  y: frame.minY + pillInsetY,
                                  width: pillWidth,
                                  height: max(frame.height - 2 * pillInsetY, size.height + 8))
                NSColor.controlAccentColor.setFill()
                NSBezierPath(roundedRect: pill, xRadius: pillRadius, yRadius: pillRadius).fill()
            }
            let origin = CGPoint(x: frame.midX - size.width / 2,
                                 y: frame.midY - size.height / 2)
            title.draw(at: origin, withAttributes: attrs)
            if index < count - 1, !selected, index + 1 != selectedSegment {
                SettingsColors.hairline.setStroke()
                let x = frame.maxX
                let path = NSBezierPath()
                path.move(to: CGPoint(x: x, y: frame.minY + 8))
                path.line(to: CGPoint(x: x, y: frame.maxY - 8))
                path.lineWidth = 1
                path.stroke()
            }
        }
    }

    override func focusRingMaskBounds(forFrame cellFrame: NSRect, in controlView: NSView) -> NSRect {
        let count = segmentCount
        guard count > 0, selectedSegment >= 0, selectedSegment < count else { return .zero }
        let font = (controlView as? NSControl)?.font ?? AppFont.font(ofSize: NSFont.systemFontSize)
        let frame = segmentFrames(in: cellFrame, font: font)[selectedSegment]
        return frame.insetBy(dx: 2, dy: pillInsetY)
    }

    override func drawFocusRingMask(withFrame cellFrame: NSRect, in controlView: NSView) {
        let bounds = focusRingMaskBounds(forFrame: cellFrame, in: controlView)
        guard !bounds.isEmpty else { return }
        NSBezierPath(roundedRect: bounds, xRadius: pillRadius, yRadius: pillRadius).fill()
    }

    /// Preferred widths from labels; call once after the control's font is set.
    func applyWidths(to control: NSSegmentedControl) {
        let font = control.font ?? AppFont.font(ofSize: NSFont.systemFontSize)
        for (index, width) in preferredWidths(font: font).enumerated() {
            control.setWidth(width, forSegment: index)
        }
    }

    func segmentIndex(at point: CGPoint, in cellFrame: NSRect, font: NSFont) -> Int? {
        segmentFrames(in: cellFrame, font: font).firstIndex { $0.contains(point) }
    }

    /// Content-sized segments (label + padding), leftover width shared evenly.
    private func segmentFrames(in cellFrame: NSRect, font: NSFont) -> [CGRect] {
        var widths = preferredWidths(font: font)
        let count = widths.count
        guard count > 0 else { return [] }
        let content = widths.reduce(0, +)
        if cellFrame.width > 0, content < cellFrame.width {
            let extra = (cellFrame.width - content) / CGFloat(count)
            widths = widths.map { $0 + extra }
        } else if cellFrame.width > 0, content > cellFrame.width {
            let scale = cellFrame.width / content
            widths = widths.map { floor($0 * scale) }
        }
        var x = cellFrame.minX
        return widths.map { width in
            let frame = CGRect(x: x, y: cellFrame.minY, width: width, height: cellFrame.height)
            x += width
            return frame
        }
    }

    private func preferredWidths(font: NSFont) -> [CGFloat] {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        return (0..<segmentCount).map { index in
            let title = (index < tabLabels.count ? tabLabels[index] : label(forSegment: index)) ?? ""
            return ceil(title.size(withAttributes: attrs).width) + 2 * labelPadX
        }
    }
}
