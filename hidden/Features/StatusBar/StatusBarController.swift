//
//  StatusBarController.swift
//  vanillaClone
//
//  Created by Thanh Nguyen on 1/30/19.
//  Copyright © 2019 Console Labs. All rights reserved.
//

import AppKit

class StatusBarController: MenuBarItemProvider {
    
    //MARK: - Variables
    private var timer:Timer? = nil
    private var autoCollapseAttempts = 0
    private var wasAutoHideEnabled = false
    private static let autoCollapseAttemptLimit = 3
    private let engineFactory: (MenuBarItemProvider) -> MenuBarEngine
    private let scheduleAutoHide: (TimeInterval, @escaping () -> Void) -> Timer
    private let autoHideDeferral: (() -> Bool)?
    private let noHideNotice: NoHideNoticePresenting?
    private var noHidePolicy = NoHideNoticePolicy()

    //MARK: - BarItems

    // Created after the saved sections are applied. An eager item shows up
    // before the hide, which is the flash at launch.
    private var btnExpandCollapse: NSStatusItem!
    private var btnAlwaysHidden:NSStatusItem? = nil

    //MARK: - Notch Overflow
    private var notchOverflowController = NotchOverflowController()
    
    var toggleItem: NSStatusItem { btnExpandCollapse }
    var alwaysHiddenItem: NSStatusItem? { btnAlwaysHidden }
    
    // How hiding is achieved lives in the engine; this class owns the items, the
    // UI, and when to collapse or expand.
    private lazy var menuBarEngine: MenuBarEngine = engineFactory(self)
    private var positionWatch: MenuBarPositionWatch?

    // Read only when the auto-hide timer fires.
    private lazy var popupGuard = AutoCollapsePopupGuard(menuBarItemOwners: { [weak self] in
        self?.menuBarEngine.menuBarItemOwners ?? []
    })
    
    private let imgIconLine = Assets.separatorLineImage
    
    private var isCollapsed: Bool {
        return menuBarEngine.state == .collapsed
    }

    private var isBtnAlwaysHiddenValidPosition: Bool {
        if !Preferences.alwaysHiddenSectionEnabled { return true }
        return menuBarEngine.isAlwaysHiddenSeparatorPlaced
    }
    
    private var isToggle = false

    #if HIDDENBAR_NATIVE_VISIBILITY
    // Presentation mode (macOS 27, direct build): the capsule, the manual switch
    // and the mirror trigger. Nil where the native engine does not run.
    private var presentationController: PresentationController?
    #endif

    // Reveal without aiming: scroll, click on empty space, pointer shake.
    private lazy var revealController = RevealController(
        host: RevealHost(
            isCollapsed: { [weak self] in self?.isCollapsed ?? false },
            isOwnMenuOpen: { [weak self] in self?.isShowingOwnMenu ?? false },
            show: { [weak self] in
                NSLog("Bar: a reveal gesture asked to expand")
                self?.menuBarEngine.userChangedBar()
                self?.expandMenubar()
            },
            hide: { [weak self] in
                self?.menuBarEngine.userChangedBar()
                self?.collapseMenuBar(userInitiated: true)
            },
            hideOffMenuBar: { [weak self] in
                guard let self = self, !self.defersCollapseApartFromPointer else { return }
                self.menuBarEngine.userChangedBar()
                self.collapseMenuBar()
            }),
        isEnabled: { trigger in
            switch trigger {
            case .scroll: return Preferences.revealOnScrollEnabled
            case .click: return Preferences.revealOnEmptyClickEnabled
            case .shake: return Preferences.revealOnShakeEnabled
            }
        },
        isSuspended: { [weak self] in self?.isPresenting ?? false },
        screens: { [weak self] in self?.menuBarBands() ?? ScreenBand.live() })
    // Tests stand in for presentation mode, which would hold a real restriction.
    var presentingOverride: Bool?
    // True while the arrow's context menu is up.
    private var isShowingOwnMenu = false
    private let glassMenu = StatusBarGlassMenuController()
    private var isWaitingForNotchItems = false

    // Presentation mode is on: the reveal gestures and the arrivals question stay
    // quiet, since the room sees the screen.
    private var isPresenting: Bool {
        #if HIDDENBAR_NATIVE_VISIBILITY
        if let presentingOverride { return presentingOverride }
        return presentationController?.isOn ?? false
        #else
        return false
        #endif
    }

    #if HIDDENBAR_NATIVE_VISIBILITY
    // Asks about apps that add a first icon (Ask Me), from the arrow.
    private lazy var arrivalsPresenter = ArrivalsPresenter(isSuppressed: { [weak self] in self?.isPresenting ?? false }, openSettings: {
        Util.showPrefWindow()
        PreferencesWindowController.shared.select(.menuBarApps)
    })
    private var arrivalsObserver: NSObjectProtocol?
    // The macOS 27 fallback-icon switch, applied at launch and on every change.
    private var agentIconObserver: NSObjectProtocol?
    // The Live Activity pill switch, applied at launch and on every change.
    private var liveActivityObserver: NSObjectProtocol?
    // The type-to-find palette (direct build, native engine). Built on first use.
    private var paletteSession: PaletteRevealSession?
    private lazy var palette: PaletteController = makePalette()
    #endif

    private var hoverMonitor: Any?
    /// Status-item `sendAction` often never delivers `rightMouseDown`; catch it here.
    private var rightClickMonitors: [Any] = []
    private var lastRightClickUptime: TimeInterval = 0
    /// Tracks left clicks on the control items: the press is only remembered (or
    /// answers a show at once), the hide runs on the release.
    /// See `installControlClickMonitor`.
    private var controlClickMonitor: Any?
    private var pendingTarget: ControlClickTarget?
    private var pendingTimestamp: TimeInterval?
    private var pendingModifiers: NSEvent.ModifierFlags = []
    /// Set when the press already showed the icons, so its release hides nothing.
    private var pressAlreadyHandled = false
    private var releaseWatchdog: Timer?
    // Global monitors get no events for this app's own windows, so a pointer
    // resting on the arrow or a separator needs a local monitor as well.
    private var hoverLocalMonitor: Any?
    private var pinnedSectionsObserver: NSObjectProtocol?
    private var pauseHidingObserver: NSObjectProtocol?
    private var hoverDwellTimer: Timer?
    // Collapse-when-pointer-leaves: the grace (or retry) timer, and whether the
    // pointer has been on the bar since it last expanded. A bar opened from the
    // keyboard with the pointer elsewhere is not closed by the next move.
    private var pointerLeftTimer: Timer?
    private var pointerVisitedBarSinceExpand = false
    #if HIDDENBAR_NATIVE_VISIBILITY
    private var pinnedDragMonitor: PinnedDragMonitor?
    #endif
    private var cachedMenuBarBands: [ScreenBand]?

    // True while the pointer sits in any screen's menu bar band, using the
    // shared auto-hide-safe height floor (including the status window's height
    // for macOS 27's 30 pt bar) when macOS auto-hides the menu bar, while
    // returning false on full-screen spaces where no menu bar is shown.
    private var isMouseInMenuBar: Bool {
        let windowHeight = btnExpandCollapse.button?.window?.frame.height ?? 0
        return ScreenGeometry.isPointInMenuBar(
            NSEvent.mouseLocation,
            screens: ScreenGeometry.current(),
            windowHeight: windowHeight,
            isMenuBarAutoHidden: ScreenGeometry.isSystemMenuBarAutoHidden()
        )
    }

    private func menuBarBands() -> [ScreenBand] {
        if let cachedMenuBarBands { return cachedMenuBarBands }
        let bands = ScreenBand.live()
        cachedMenuBarBands = bands
        return bands
    }

    // The preferences window is an ordinary app window, not in the menu bar, so
    // the mouse-in-menubar guard does not cover it. Only relevant while a
    // full-bar Shift-click has the app `.regular`: it can be key then, so
    // auto-collapse must not dismiss Settings (#170).
    private var isPreferencesWindowVisible: Bool {
        (isFullBarHeld || wantsFullBar) && PreferencesWindowController.isVisible
    }
    
    //MARK: - Methods
    init(engineFactory: @escaping (MenuBarItemProvider) -> MenuBarEngine = { MenuBarEngineFactory.make(items: $0) },
         scheduleAutoHide: @escaping (TimeInterval, @escaping () -> Void) -> Timer = { delay, fire in
             Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { _ in fire() }
         },
         autoHideDeferral: (() -> Bool)? = nil,
         noHideNotice: NoHideNoticePresenting? = nil) {
        self.engineFactory = engineFactory
        self.scheduleAutoHide = scheduleAutoHide
        self.autoHideDeferral = autoHideDeferral
        #if HIDDENBAR_NATIVE_VISIBILITY
        self.noHideNotice = noHideNotice ?? ArrowNoticePresenter()
        #else
        self.noHideNotice = noHideNotice
        #endif
        // Saved sections name the allow-list. Apply that before the arrow exists,
        // after MenuBarAgent has been given this launch's positions.
        #if HIDDENBAR_NATIVE_VISIBILITY
        if AppDefaults.allowsHostSideEffects {
            MenuBarAgentOrder.applyAtLaunch { [weak self] in
                self?.positionWatch = MenuBarPositionWatch { [weak self] in
                    self?.menuBarEngine.refreshHeldLayout()
                }
                self?.beginStatusBar()
            }
        } else {
            beginStatusBar()
        }
        #else
        beginStatusBar()
        #endif
    }

    private func beginStatusBar() {
        menuBarEngine.hideBeforeArrowExists { [weak self] hid in
            self?.installChrome(alreadyHidden: hid)
        }
    }

    // Status items and monitors. After a launch hide, or at once when the saved
    // sections could not be applied. The log line is the proof a Shift-click
    // never rebuilds the controller: it appears once per process.
    private func installChrome(alreadyHidden: Bool) {
        if btnExpandCollapse == nil {
            btnExpandCollapse = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }
        NSLog("HiddenBar: StatusBarController init (status items created once)")
        setupUI()
        restoreRemovedStatusItems()
        Preferences.areSeparatorsHidden = true
        setupAlwayHideStatusBar()
        syncHoverToExpand()
        revealController.sync()
        NotificationCenter.default.addObserver(self, selector: #selector(syncHoverToExpand), name: .prefsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(syncReveal), name: .prefsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleScreenParametersChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateAutoHide), name: .prefsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(syncActivationPolicyWithFullStatusBar), name: .useFullStatusBarToggle, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshArrow), name: .stealthExpandIconToggle, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshArrow), name: .arrowStyleChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resignFullBar), name: NSApplication.didResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(adoptHeldPresentationOnActivation), name: NSApplication.didBecomeActiveNotification, object: nil)
        watchAccessibilityPermission()
        startArrivals()
        watchAgentIcon()
        watchLiveActivity()
        #if DEBUG
        installDebugHooks()
        #endif
        if alreadyHidden {
            #if HIDDENBAR_NATIVE_VISIBILITY
            presentationController?.syncMirror()
            #endif
            adjustAfterArrowAppears(retriesLeft: 52)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.collapseAtLaunch()
            }
        }
        autoCollapseIfNeeded()
    }

    deinit {
        timer?.invalidate()
        pendingDeactivation?.invalidate()
        NotificationCenter.default.removeObserver(self)
        pinnedSectionsObserver.map(NotificationCenter.default.removeObserver)
        pauseHidingObserver.map(NotificationCenter.default.removeObserver)
        agentIconObserver.map(NotificationCenter.default.removeObserver)
        liveActivityObserver.map(NotificationCenter.default.removeObserver)
        hoverDwellTimer?.invalidate()
        pointerLeftTimer?.invalidate()
        if let monitor = hoverLocalMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = hoverMonitor {
            NSEvent.removeMonitor(monitor)
        }
        rightClickMonitors.forEach { NSEvent.removeMonitor($0) }
        rightClickMonitors.removeAll()
        if let monitor = controlClickMonitor { NSEvent.removeMonitor(monitor) }
        controlClickMonitor = nil
        releaseWatchdog?.invalidate()
        releaseWatchdog = nil
        #if HIDDENBAR_NATIVE_VISIBILITY
        pinnedDragMonitor?.stop()
        #endif
    }

    // Opt-in via the Preferences checkbox (or `defaults write com.dwarvesv.minimalbar
    // hoverToExpand -bool true` before launch), or collapseWhenPointerLeaves. No
    // monitor exists unless one of them is true; flipping hover in Settings
    // installs or removes the monitors at once.
    @objc private func syncHoverToExpand() {
        guard Preferences.hoverToExpand || Preferences.collapseWhenPointerLeaves else {
            if let monitor = hoverMonitor { NSEvent.removeMonitor(monitor) }
            if let monitor = hoverLocalMonitor { NSEvent.removeMonitor(monitor) }
            hoverMonitor = nil
            hoverLocalMonitor = nil
            cancelHoverDwell()
            cancelPointerLeft()
            return
        }
        // Only one of the two may be on: drop the other's pending timer at once.
        if !Preferences.hoverToExpand { cancelHoverDwell() }
        if !Preferences.collapseWhenPointerLeaves {
            cancelPointerLeft()
            pointerVisitedBarSinceExpand = false
        }
        guard hoverMonitor == nil else { return }
        NSLog("HoverToExpand: installing global and local mouse monitors")
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.handleHoverMouseMoved()
        }
        hoverLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.handleHoverMouseMoved()
            return event
        }
    }

    private func handleHoverMouseMoved() {
        let inBar = isMouseInMenuBar
        if isCollapsed {
            cancelPointerLeft()
            handleHoverWhileCollapsed(inBar: inBar)
        } else {
            cancelHoverDwell()
            handlePointerWhileExpanded(inBar: inBar)
        }
    }

    // The dwell (Preferences.hoverToExpandDelay, 0.3 s unless set) keeps a
    // pointer merely passing through from expanding the bar; 0 expands at once.
    private func handleHoverWhileCollapsed(inBar: Bool) {
        guard Preferences.hoverToExpand, inBar else {
            cancelHoverDwell()
            return
        }
        guard hoverDwellTimer == nil else { return }
        let dwell = Preferences.hoverToExpandDelay
        guard dwell > 0 else {
            expandFromHover()
            return
        }
        hoverDwellTimer = Self.scheduleCommonModes(dwell) { [weak self] in
            guard let self = self else { return }
            self.hoverDwellTimer = nil
            // The monitors stay while collapseWhenPointerLeaves is on, so hover
            // may have been turned off since this timer started.
            if Preferences.hoverToExpand && self.isCollapsed && self.isMouseInMenuBar {
                self.expandFromHover()
            }
        }
    }

    private func handlePointerWhileExpanded(inBar: Bool) {
        guard Preferences.collapseWhenPointerLeaves else {
            cancelPointerLeft()
            return
        }
        if inBar {
            pointerVisitedBarSinceExpand = true
            cancelPointerLeft()
            return
        }
        guard pointerVisitedBarSinceExpand, pointerLeftTimer == nil else { return }
        let grace = Preferences.collapseWhenPointerLeavesDelay
        guard grace > 0 else {
            collapseAfterPointerLeft()
            return
        }
        schedulePointerLeftCheck(after: grace)
    }

    // A menu or popup from an icon, the Settings window or this app's own menu
    // holds the bar open; the check then runs again every half second (not on
    // every move, which would read the window list each time).
    private func collapseAfterPointerLeft() {
        guard !isCollapsed, !isMouseInMenuBar else { return }
        if isShowingOwnMenu || defersCollapseApartFromPointer {
            schedulePointerLeftCheck(after: 0.5)
            return
        }
        // One collapse per visit. The native collapse is async and can be
        // refused, so isCollapsed may stay false; without this reset every
        // move off the bar would read the window list and collapse again.
        pointerVisitedBarSinceExpand = false
        menuBarEngine.userChangedBar()
        collapseMenuBar()
    }

    private func schedulePointerLeftCheck(after seconds: TimeInterval) {
        pointerLeftTimer?.invalidate()
        pointerLeftTimer = Self.scheduleCommonModes(seconds) { [weak self] in
            guard let self = self else { return }
            self.pointerLeftTimer = nil
            if Preferences.collapseWhenPointerLeaves {
                self.collapseAfterPointerLeft()
            }
        }
    }

    private func cancelHoverDwell() {
        hoverDwellTimer?.invalidate()
        hoverDwellTimer = nil
    }

    private func cancelPointerLeft() {
        pointerLeftTimer?.invalidate()
        pointerLeftTimer = nil
    }

    // Common modes: a timer in the default mode alone stalls while the run
    // loop tracks events (a highlighted status button, an open menu).
    private static func scheduleCommonModes(_ seconds: TimeInterval, _ fire: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in fire() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    private func expandFromHover() {
        menuBarEngine.userChangedBar()
        expandMenubar()
    }
    
    // Same rule as hover: monitors exist only while their pref is on.
    @objc private func syncReveal() {
        revealController.sync()
    }

    @objc private func handleScreenParametersChanged() {
        // Re-apply the recomputed length to the LIVE item when collapsed, or a
        // display hot-plug leaves the separator at a stale length (PR #354).
        cachedMenuBarBands = nil
        let wasCollapsed = isCollapsed
        menuBarEngine.invalidateLayout()
        #if HIDDENBAR_NATIVE_VISIBILITY
        SystemOverflowNotice.shared.invalidateCachedChecks()
        presentationController?.syncMirror()
        #endif
        if wasCollapsed && Preferences.areSeparatorsHidden {
            menuBarEngine.updateAlwaysHiddenSection(enabled: Preferences.alwaysHiddenSectionEnabled, separatorHidden: true)
        }
    }
    
    private func restoreRemovedStatusItems() {
        // Cmd-dragging a status item off the bar is persisted by macOS via
        // autosaveName, leaving the app running but unreachable. These items are
        // the app's only UI, so they self-restore at launch.
        btnExpandCollapse.isVisible = true
        // A click on the macOS 27 clock expands and collapses the bar as the arrow does.
        if let native = menuBarEngine as? NativeVisibilityEngine {
            native.expandBar = { [weak self] in
                NSLog("Bar: the engine asked to expand")
                self?.expandMenubar()
            }
            native.collapseBar = { [weak self] in
                NSLog("Bar: the engine asked to collapse")
                self?.collapseMenuBar()
            }
            native.expandBarForCapture = { [weak self] in
                NSLog("Bar: a microphone or camera asked to expand")
                self?.expandMenubar(activatingApp: false)
            }
            MenuBarPositionSync.onMirrorCommitted = { [weak native] in
                native?.refreshHeldLayout()
            }
            // MenuBarAgent keys with no `bundle::` in it (the agent lost the
            // owner) still draw an icon: map the key's number through the arrow
            // and separator frames to a screen x, then ask the last inventory
            // read which bundle draws there. One display: AppKit and
            // Accessibility share the x axis.
            MenuBarPositionSync.anonymousBundleResolver = { [weak self, weak native] _, position, arrowAgent, separatorAgent in
                guard let self, let native, let separatorAgent,
                      separatorAgent > arrowAgent,
                      let arrow = self.btnExpandCollapse.button?.window?.frame,
                      let sep = self.btnAlwaysHidden?.button?.window?.frame,
                      sep.midX != arrow.midX else { return nil }
                let unit = (sep.midX - arrow.midX) / (separatorAgent - arrowAgent)
                let x = arrow.midX + (position - arrowAgent) * unit
                return native.inventoryBundle(nearAXCenter: x, tolerance: abs(unit) * 4)
            }
            pinnedSectionsObserver = NotificationCenter.default.addObserver(forName: .pinnedSectionsChanged, object: nil, queue: .main) { [weak native] note in
                guard let native = native, note.object as AnyObject? !== native else { return }
                native.pinnedSectionsDidChange()
            }
            pauseHidingObserver = NotificationCenter.default.addObserver(forName: .prefsChanged, object: nil, queue: .main) { [weak native] _ in
                native?.pauseHidingDidChange()
            }
            native.onUserChangedBar = { [weak self] in
                #if HIDDENBAR_NATIVE_VISIBILITY
                self?.paletteSession?.userChangedBar()
                #endif
            }
            #if HIDDENBAR_NATIVE_VISIBILITY
            presentationController = PresentationController(engine: native, arrowButton: { [weak self] in self?.btnExpandCollapse.button })
            startPinnedDragMonitor()
            #endif
        }
    }

    #if HIDDENBAR_NATIVE_VISIBILITY
    private func startPinnedDragMonitor() {
        pinnedDragMonitor?.stop()
        pinnedDragMonitor = PinnedDragMonitor(
            isEnabled: { Preferences.pinnedSectionsEnabled },
            arrowFrame: { [weak self] in self?.btnExpandCollapse.button?.window?.frame },
            alwaysHiddenFrame: { [weak self] in
                guard Preferences.alwaysHiddenSectionEnabled else { return nil }
                return self?.btnAlwaysHidden?.button?.window?.frame
            },
            ignoringDrags: { UserDefaultsDragLocks().bundles },
            currentSection: { UserDefaultsPinnedSections().sections[$0] },
            apply: { section, bundle in
                PinnedSectionEdits.set(section, for: bundle, in: UserDefaultsPinnedSections())
            },
            applyMany: { updates in
                PinnedSectionEdits.setMany(updates, in: UserDefaultsPinnedSections())
            },
            canRezoneAll: { [weak self] in self?.isCollapsed == false })
        pinnedDragMonitor?.start()
    }
    #endif

    // Hide at once. The arrow check runs afterwards and adjusts the hold.
    private func collapseAtLaunch() {
        // Tuck always-hidden for #224 without refreshing the expanded hold: that
        // would race the collapse below and leave the bar open at launch.
        Preferences.areSeparatorsHidden = true
        menuBarEngine.updateAlwaysHiddenSection(
            enabled: Preferences.alwaysHiddenSectionEnabled,
            separatorHidden: true,
            refreshExpanded: false)
        #if HIDDENBAR_NATIVE_VISIBILITY
        // A display already mirrored at launch starts presentation mode now that
        // the items are placed, so the first collapse already holds the strict list.
        presentationController?.syncMirror()
        #endif
        // Not `automatic:`. Launch must hide even when auto-collapse guards fail.
        collapseMenuBar()
        adjustAfterArrowAppears(retriesLeft: 52)
    }

    // The launch hide does not wait for the arrow. Once it is on the bar, the
    // engine re-reads and adjusts. While it is still a left-edge ghost, ask again.
    private func adjustAfterArrowAppears(retriesLeft: Int) {
        if menuBarEngine.realignCollapsedBarToArrow() || retriesLeft == 0 { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.adjustAfterArrowAppears(retriesLeft: retriesLeft - 1)
        }
    }

    // macOS 27: Preferences shows the missing permission, and a grant hides at
    // once instead of after the next click or a relaunch.
    private func watchAccessibilityPermission() {
        let permission = AccessibilityPermission.shared
        permission.onChange = {
            NotificationCenter.default.post(name: .accessibilityPermissionChanged, object: nil)
        }
        permission.onRestored = { [weak self] in self?.collapseMenuBar() }
    }

    private func setupUI() {
        configureToggleItem()

        installRightClickMonitor()
        installControlClickMonitor()
    }

    /// Everything the arrow needs once its item exists.
    private func configureToggleItem() {
        if let button = btnExpandCollapse.button {
            button.target = self
            button.action = #selector(self.btnExpandCollapsePressed(sender:))
            // Press only: the handler tracks the release itself when hiding.
            button.sendAction(on: [.leftMouseDown])
        }
        // A launch hide finishes before this item exists, so the collapse
        // callback never runs. The image still has to match that state,
        // including a transparent arrow when stealth is on.
        refreshArrow()
        // macOS persists an autosaved item's position and visibility in the app's
        // preferences domain, so a test host leaves its items unnamed.
        if AppDefaults.allowsHostSideEffects {
            btnExpandCollapse.autosaveName = "hiddenbar_expandcollapse";
        }
    }

    private func installRightClickMonitor() {
        rightClickMonitors.forEach { NSEvent.removeMonitor($0) }
        rightClickMonitors.removeAll()
        // Local only: local+global both saw the same click and the second call
        // toggled the menu closed (flash). Status-item windows belong to us.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown, handler: { [weak self] event in
            guard let self, let button = self.statusButtonAtMouse() else { return event }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - self.lastRightClickUptime > 0.35 else { return nil }
            self.lastRightClickUptime = now
            // Toggle closed here when the menu is up; dismiss monitors skip our
            // status icons so they do not close-then-reopen on the same click.
            if self.glassMenu.isShown {
                self.glassMenu.close()
                return nil
            }
            self.performExpandCollapseAction(on: button, event: event)
            return nil
        }) {
            rightClickMonitors.append(monitor)
        }
    }

    private func statusButtonAtMouse() -> NSStatusBarButton? {
        statusButton(containing: NSEvent.mouseLocation)
    }

    private func statusButton(containing point: CGPoint) -> NSStatusBarButton? {
        let buttons = [btnExpandCollapse.button, btnAlwaysHidden?.button]
        for button in buttons.compactMap({ $0 }) {
            guard let window = button.window else { continue }
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            if frame.contains(point) { return button }
        }
        return nil
    }

    // A status item's own action fires while the press is still down, and it cannot
    // wait for the release in the window queue: by then that queue already holds a
    // release-shaped event, so the wait ends immediately and the item acts on the
    // press. Click tracking runs on our own event stream instead: the press is only
    // remembered, and the item acts on the real release. Showing is the exception,
    // since it reacts to the press so the icons arrive at once.
    private func installControlClickMonitor() {
        guard controlClickMonitor == nil else { return }
        controlClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
                self?.trackControlClick(event)
                return event
            }
    }

    /// The control items a click can belong to.
    private enum ControlClickTarget: Equatable {
        case arrow
        case alwaysHidden
    }

    private func trackControlClick(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            clearPendingPress()
            pressAlreadyHandled = false
            guard let target = clickTarget(atEvent: event) else {
                MenuBarPositionSync.controlClickInProgress = false
                return
            }
            MenuBarPositionSync.controlClickInProgress = !event.modifierFlags.contains(.command)
            // ⌘-drag re-zones the menu bar: leave that press to the system.
            guard !event.modifierFlags.contains(.command) else { return }
            pendingTarget = target
            // A status-item press carries no modifier flags on macOS 27 (#434),
            // so the live keyboard state is folded in here, while the key is
            // still down. Reading it on the release instead is too late: that
            // path can be up to a watchdog tick later, by which time Shift or
            // Option are often already off and the click reads as a plain one.
            pendingModifiers = event.modifierFlags.union(NSEvent.modifierFlags)
            // Showing answers the press: the bar fills out away from the pointer,
            // so nothing moves under it. Hiding waits for the release.
            if target == .arrow, isCollapsed, let button = btnExpandCollapse.button {
                pressAlreadyHandled = true
                performExpandCollapseAction(
                    on: button, event: event,
                    optionPressed: ExpandCollapseActionResolver.isOptionPressed(
                        eventFlags: event.modifierFlags, liveFlags: NSEvent.modifierFlags),
                    shiftPressed: ExpandCollapseActionResolver.isShiftPressed(
                        eventFlags: event.modifierFlags, liveFlags: NSEvent.modifierFlags))
                return
            }
            // The always-hidden control's Option-click is a show too: the icons
            // beyond its section come back at once. Its plain click (tuck) and the
            // Option-click that puts those icons away wait for the release.
            if target == .alwaysHidden,
               ExpandCollapseActionResolver.isOptionPressed(
                   eventFlags: event.modifierFlags, liveFlags: NSEvent.modifierFlags),
               !menuBarEngine.isForceHiddenRevealed {
                pressAlreadyHandled = true
                toggleForceHiddenReveal()
                return
            }
            pendingTimestamp = event.timestamp
            startReleaseWatchdog()
        case .leftMouseDragged:
            // Dragged off the item: this gesture no longer counts as a click.
            guard pendingTimestamp != nil, clickTarget(atEvent: event) == nil else { return }
            clearPendingPress()
        case .leftMouseUp:
            MenuBarPositionSync.controlClickInProgress = false
            // A press that already showed its icons is spent: its release hides nothing.
            guard !pressAlreadyHandled, let pressTimestamp = pendingTimestamp,
                  let target = clickTarget(atEvent: event), target == pendingTarget,
                  // The release has to be the one that follows this press.
                  event.timestamp >= pressTimestamp else {
                clearPendingPress()
                return
            }
            finishClick(on: target, releaseEvent: event, releaseModifiers: event.modifierFlags)
        default:
            break
        }
    }

    // The press is over: run its action. `releaseEvent` is nil when the release was
    // recovered by the watchdog rather than delivered as an event.
    private func finishClick(on target: ControlClickTarget, releaseEvent: NSEvent?,
                             releaseModifiers: NSEvent.ModifierFlags) {
        guard pendingTimestamp != nil else { return }
        let modifiersAtPress = pendingModifiers
        clearPendingPress()
        releaseWatchdog?.invalidate()
        releaseWatchdog = nil
        switch target {
        case .arrow:
            guard let button = btnExpandCollapse.button else { return }
            performExpandCollapseAction(on: button, event: releaseEvent,
                                        optionPressed: isOptionHeld(pressModifiers: modifiersAtPress,
                                                                    releaseModifiers: releaseModifiers),
                                        shiftPressed: isShiftHeld(pressModifiers: modifiersAtPress,
                                                                  releaseModifiers: releaseModifiers))
        case .alwaysHidden:
            // Option asks for more instead of less: the force-hidden icons beyond
            // this section come back too.
            if isOptionHeld(pressModifiers: modifiersAtPress, releaseModifiers: releaseModifiers) {
                toggleForceHiddenReveal()
            } else {
                hideAlwaysHiddenSection()
            }
        }
    }

    // Option and Shift are often released before the button: keep what the press
    // saw too, or an Option-click would degrade into a plain click.
    private func isOptionHeld(pressModifiers: NSEvent.ModifierFlags,
                              releaseModifiers: NSEvent.ModifierFlags) -> Bool {
        return ExpandCollapseActionResolver.isOptionPressed(
            eventFlags: pressModifiers, liveFlags: NSEvent.modifierFlags)
            || ExpandCollapseActionResolver.isOptionPressed(
                eventFlags: releaseModifiers, liveFlags: NSEvent.modifierFlags)
    }

    private func isShiftHeld(pressModifiers: NSEvent.ModifierFlags,
                             releaseModifiers: NSEvent.ModifierFlags) -> Bool {
        return ExpandCollapseActionResolver.isShiftPressed(
            eventFlags: pressModifiers, liveFlags: NSEvent.modifierFlags)
            || ExpandCollapseActionResolver.isShiftPressed(
                eventFlags: releaseModifiers, liveFlags: NSEvent.modifierFlags)
    }

    // The status item's own tracking may consume the release, leaving the click open
    // forever. Poll the pointer while the press is pending and finish the click from
    // where the release landed.
    private func startReleaseWatchdog() {
        releaseWatchdog?.invalidate()
        releaseWatchdog = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            guard let target = self.pendingTarget else {
                timer.invalidate()
                self.releaseWatchdog = nil
                return
            }
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            self.releaseWatchdog = nil
            guard self.pointerTarget() == target else {
                self.clearPendingPress()
                return
            }
            self.finishClick(on: target, releaseEvent: nil, releaseModifiers: NSEvent.modifierFlags)
        }
    }

    private func clearPendingPress() {
        pendingTimestamp = nil
        pendingTarget = nil
        MenuBarPositionSync.controlClickInProgress = false
    }

    private func clickTarget(atEvent event: NSEvent) -> ControlClickTarget? {
        if isPointInside(btnExpandCollapse.button, atEvent: event) { return .arrow }
        if isPointInside(btnAlwaysHidden?.button, atEvent: event) { return .alwaysHidden }
        return nil
    }

    private func pointerTarget() -> ControlClickTarget? {
        let pointer = NSEvent.mouseLocation
        if isPointInside(btnExpandCollapse.button, atScreenPoint: pointer) { return .arrow }
        if isPointInside(btnAlwaysHidden?.button, atScreenPoint: pointer) { return .alwaysHidden }
        return nil
    }

    // Status-item clicks normally carry our own window; the ones that arrive
    // without it are resolved from the live pointer instead.
    private func isPointInside(_ button: NSStatusBarButton?, atEvent event: NSEvent) -> Bool {
        guard let button = button, let window = button.window else { return false }
        let locationInWindow = event.window === window
            ? event.locationInWindow
            : window.convertPoint(fromScreen: NSEvent.mouseLocation)
        return button.bounds.contains(button.convert(locationInWindow, from: nil))
    }

    private func isPointInside(_ button: NSStatusBarButton?, atScreenPoint point: CGPoint) -> Bool {
        guard let button = button, let window = button.window else { return false }
        let locationInWindow = window.convertPoint(fromScreen: point)
        return button.bounds.contains(button.convert(locationInWindow, from: nil))
    }

    @objc func btnExpandCollapsePressed(sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        // Right-click is handled by `rightClickMonitor`, not sendAction.
        if event?.type == .rightMouseDown || event?.type == .rightMouseUp {
            return
        }
        // A real left click is owned by `trackControlClick`: it shows on the press
        // and hides on the release. This action then only answers accessibility
        // presses, which arrive without an event at all.
        if event != nil && (pendingTimestamp != nil || pressAlreadyHandled) { return }
        guard let press = event else {
            // AXPress synthesis (VoiceOver) carries no NSEvent: act as a plain click.
            pressAlreadyHandled = false
            performExpandCollapseAction(on: sender, event: nil)
            return
        }
        guard press.type == .leftMouseDown else { return }
        // ⌘-drag re-zones the menu bar. Leave the press alone so the drag reads a
        // layout this click did not change.
        guard !press.modifierFlags.contains(.command) else { return }
        // The monitor did not see this press (an unusual delivery). Answer it here
        // rather than wait for a release: the window queue hands over a
        // release-shaped event at press time, so that wait ends immediately and
        // would act on the press anyway.
        performExpandCollapseAction(
            on: sender, event: press,
            optionPressed: ExpandCollapseActionResolver.isOptionPressed(
                eventFlags: press.modifierFlags, liveFlags: NSEvent.modifierFlags),
            shiftPressed: ExpandCollapseActionResolver.isShiftPressed(
                eventFlags: press.modifierFlags, liveFlags: NSEvent.modifierFlags))
    }

    private func performExpandCollapseAction(on sender: NSStatusBarButton, event: NSEvent?,
                                             optionPressed: Bool? = nil, shiftPressed: Bool? = nil) {
        // AXPress synthesis carries no NSEvent; the resolver maps nil to .toggle
        // so VoiceOver can operate the bar.
        let option = optionPressed
            ?? ExpandCollapseActionResolver.isOptionPressed(eventFlags: event?.modifierFlags, liveFlags: NSEvent.modifierFlags)
        let shift = shiftPressed
            ?? ExpandCollapseActionResolver.isShiftPressed(eventFlags: event?.modifierFlags, liveFlags: NSEvent.modifierFlags)
        let action = ExpandCollapseActionResolver.action(eventType: event?.type, optionPressed: option, shiftPressed: shift,
                                                         rightClick: Preferences.rightClickAction)
        NSLog("Click: \(action) (option \(option), shift \(shift), event \(event.map { "\($0.type.rawValue)" } ?? "none"))")
        // Context menu toggles itself; any other press dismisses it first.
        if action != .contextMenu { glassMenu.close() }
        if action.closesArrowPopovers { closeArrowPopovers() }
        switch action {
        case .ignore:
            break
        case .toggle:
            // The first click of a double click already toggled; the second
            // does what a double press of the shortcut does.
            if opensSystemOverflowOnDoublePress, arrowClicks.isDoublePress(at: Date()) {
                return expandAndOpenSystemOverflow()
            }
            let wasCollapsed = isCollapsed
            self.expandCollapseIfNeeded()
            if wasCollapsed && action.mayShowArrivalsPrompt { showArrivalsIfWaiting() }
        case .toggleFullBar:
            // Shift-click only switches the app between active and inactive. It
            // never shows or hides a section, and nothing else follows it.
            self.toggleFullBar()
        case .contextMenu:
            // Right-click opens the app's menu from either control (#356), so
            // settings stay reachable whatever the user aims at.
            // The separators/always-hidden toggle stays on option-click.
            // With right-click set to the always-hidden icons, Option-right-click.
            showContextMenu(from: sender)
        case .toggleSeparators:
            // Option-click lands here, and a plain right-click when the user
            // picked "Show always-hidden icons" for it. Both toggle: a second
            // Option-click tucks the section again.
            self.showHideSeparatorsAndAlwayHideArea()
        }
    }

    // Liquid Glass menu centered under the status icon. Not NSMenu.popUp /
    // performClick: those either steal the wrong anchor or re-enter this
    // button's action handler (SIGSEGV). The panel dismisses on outside click
    // or Escape; `isShowingOwnMenu` tracks the open state for auto-collapse.
    private func showContextMenu(from button: NSStatusBarButton) {
        // Right-click toggles: open when closed, close when already shown.
        // Same-click twin delivery is debounced in `installRightClickMonitor`.
        if glassMenu.isShown {
            glassMenu.close()
            return
        }
        glassMenu.show(entries: contextMenuEntries(), from: button,
                       shouldIgnoreDismissAt: { [weak self] point in
                           self?.statusButton(containing: point) != nil
                       }) { [weak self] open in
            self?.isShowingOwnMenu = open
        }
    }
    
    /// Option-click: toggle whether always-hidden icons are shown with the bar.
    func showHideSeparatorsAndAlwayHideArea() {
        if Preferences.areSeparatorsHidden {
            Preferences.areSeparatorsHidden = false
            // The expand below holds the new list itself. Rebuilding the expanded
            // hold here as well applied the same list a second time, 60 ms later,
            // and macOS reflowed the bar for each one: the icons arrived in two
            // waves. `hideSeparators` skips the same refresh for the same reason.
            menuBarEngine.updateAlwaysHiddenSection(
                enabled: Preferences.alwaysHiddenSectionEnabled, separatorHidden: false,
                refreshExpanded: false)
            menuBarEngine.userChangedBar()
            if isCollapsed {
                expandMenubar(userInitiated: true, revealAlwaysHidden: true)
            } else {
                menuBarEngine.expand()
            }
        } else {
            hideSeparators()
        }
    }

    private func hideSeparators(refreshExpanded: Bool = true) {
        guard isBtnAlwaysHiddenValidPosition else { return }
        Preferences.areSeparatorsHidden = true
        menuBarEngine.updateAlwaysHiddenSection(
            enabled: Preferences.alwaysHiddenSectionEnabled,
            separatorHidden: true,
            refreshExpanded: refreshExpanded)
    }
    
    func expandCollapseIfNeeded(fullBarOnce: Bool = false) {
        //prevented rapid click cause icon show many in Dock
        if isToggle {return}
        isToggle = true
        if fullBarOnce && isCollapsed { fullBarThisExpansion = true }
        menuBarEngine.userChangedBar()
        // Without Accessibility the collapse below hides nothing; show the
        // Preferences, which explain what is missing, instead of a dead click.
        if AccessibilityPermission.shared.arrowClickOpensPreferences(isCollapsed: isCollapsed) {
            Util.showPrefWindow()
        }
        if isCollapsed {
            expandMenubar(userInitiated: true)
        } else {
            collapseMenuBar(userInitiated: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.isToggle = false
        }
    }
    
    private var shortcutPresses = DoublePressDetector(interval: NSEvent.doubleClickInterval)
    private var arrowClicks = DoublePressDetector(interval: NSEvent.doubleClickInterval)
    #if HIDDENBAR_NATIVE_VISIBILITY
    private lazy var systemOverflow = SystemOverflowIndicator()
    #endif

    private var opensSystemOverflowOnDoublePress: Bool {
        #if HIDDENBAR_NATIVE_VISIBILITY
        return menuBarEngine is NativeVisibilityEngine && Preferences.doublePressRevealsSystemOverflow
        #else
        return false
        #endif
    }

    // A single press toggles as before. A double press, when enabled, ends with
    // the bar expanded and macOS's « open.
    func handleShortcutPress() {
        guard opensSystemOverflowOnDoublePress, shortcutPresses.isDoublePress(at: Date()) else {
            return expandCollapseIfNeeded()
        }
        expandAndOpenSystemOverflow()
    }

    // Ends expanded with macOS's « open, whichever way the first press or click
    // of the pair went. The toggle guard is bypassed: it would drop this press.
    private func expandAndOpenSystemOverflow() {
        #if HIDDENBAR_NATIVE_VISIBILITY
        menuBarEngine.userChangedBar()
        if isCollapsed {
            expandMenubar(userInitiated: true)
        } else if menuBarEngine.state == .calibrating {
            // The first press started a collapse that has not landed yet;
            // expanding supersedes it, and its completion never runs.
            menuBarEngine.expand()
            btnExpandCollapse.button?.image = Assets.collapseImage
            autoCollapseIfNeeded()
        }
        guard menuBarEngine.state == .expanded else { return }
        systemOverflow.openWhenShown { [weak self] in
            self?.menuBarEngine.state == .expanded
        }
        #endif
    }

    private func collapseMenuBar(userInitiated: Bool = false, automatic: Bool = false) {
        NSLog("Bar: collapse asked (userInitiated \(userInitiated), automatic \(automatic), state \(menuBarEngine.state), pointerInBar \(isMouseInMenuBar))")
        guard !isCollapsed else { return }
        guard menuBarEngine.isArrangementValid && menuBarEngine.state != .calibrating else {
            if automatic { autoCollapseIfNeeded() }
            return
        }
        if automatic {
            guard syncAutoHideState(), autoCollapseAttempts < Self.autoCollapseAttemptLimit else { return }
            autoCollapseAttempts += 1
            timer?.invalidate()
            timer = nil
        }
        if !Preferences.areSeparatorsHidden
            && menuBarEngine.separatorsHiddenForCollapse(current: Preferences.areSeparatorsHidden) {
            // Flag only: do not refresh the expanded hold before collapse.
            hideSeparators(refreshExpanded: false)
        }

        menuBarEngine.collapse { [weak self] result in
            guard let self = self else { return }
            NSLog("Bar: collapse finished \(result)")
            switch result {
            case .collapsed, .collapsedNothingHidden:
                self.didCollapseMenuBar(userInitiated: userInitiated)
            case .unavailable, .refused:
                self.didFailToCollapseMenuBar()
                if automatic { self.autoCollapseIfNeeded() }
            }
            self.explainNothingHidden(result, userInitiated: userInitiated)
        }
    }

    // A click that hid nothing says why, once per reason. A timer attempt stays
    // quiet: it retries by itself and the user did not ask.
    private func explainNothingHidden(_ result: CollapseResult, userInitiated: Bool) {
        guard let reason = result.noHideReason, let notice = noHideNotice,
              noHidePolicy.shouldShow(reason, userInitiated: userInitiated, isNoticeShowing: notice.isShown),
              notice.show(reason, from: btnExpandCollapse.button) else { return }
        noHidePolicy.recordShown(reason)
    }

    private var fullBarThisExpansion = false

    private var wantsFullBar: Bool {
        Preferences.useFullStatusBarOnExpandEnabled || fullBarThisExpansion
    }

    /// True while the app is the active one: set by a Shift-click, cleared by the
    /// next one or when the focus goes elsewhere. Expanding, collapsing and every
    /// other path leave it alone, so nothing but Shift-click changes it.
    private var isFullBarHeld = false

    private func didFailToCollapseMenuBar() {
        cancelPendingDeactivation()
        if let button = btnExpandCollapse.button {
            button.image = Assets.collapseImage
        }
        if wantsFullBar {
            NSApp.setActivationPolicy(.regular)
        }
    }

    private var collapsedArrowImage: NSImage? {
        Assets.toggleImage(style: Preferences.arrowStyle, isCollapsed: true,
                           stealthEnabled: Preferences.stealthExpandIconEnabled)
    }

    // Applies a stealth or arrow-style change to an arrow that is already on screen.
    @objc private func refreshArrow() {
        btnExpandCollapse.button?.image = isCollapsed ? collapsedArrowImage : Assets.collapseImage
    }

    private func didCollapseMenuBar(userInitiated: Bool) {
        autoCollapseAttempts = 0
        timer?.invalidate()
        timer = nil
        if let button = btnExpandCollapse.button {
            button.image = collapsedArrowImage
        }
        if wantsFullBar {
            deactivateAfterCollapse()
        }
        fullBarThisExpansion = false
        revealController.barDidCollapse()
        #if HIDDENBAR_NATIVE_VISIBILITY
        if userInitiated {
            SystemOverflowNotice.shared.checkAfterCollapse(arrow: btnExpandCollapse,
                                                           isCollapsed: { [weak self] in self?.isCollapsed ?? false })
        }
        #endif
    }

    private var pendingDeactivation: Timer?

    private func cancelPendingDeactivation() {
        pendingDeactivation?.invalidate()
        pendingDeactivation = nil
    }

    private func deactivateAfterCollapse() {
        cancelPendingDeactivation()
        guard NSApp.isActive, pointerIsInSelfHidingMenuBar else { return deactivateNow() }
        let deadline = Date().addingTimeInterval(FullBarActivation.deactivationWaitLimit)
        NSLog("FullBar: the pointer is in a menu bar that hides by itself; handing focus back once it leaves")
        pendingDeactivation = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard NSApp.isActive, self.pointerIsInSelfHidingMenuBar, Date() < deadline else {
                self.cancelPendingDeactivation()
                if self.isCollapsed { self.deactivateNow() }
                return
            }
        }
    }

    private func deactivateNow() {
        NSApp.setActivationPolicy(.accessory)
        NSApp.deactivate()
    }

    private var pointerIsInSelfHidingMenuBar: Bool {
        let screens = NSScreen.screens.map { FullBarActivation.Screen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        let barHeight = max(btnExpandCollapse.button?.window?.frame.height ?? 0, NSStatusBar.system.thickness)
        return FullBarActivation.waitsBeforeDeactivating(pointer: NSEvent.mouseLocation, screens: screens, barHeight: barHeight)
    }

    private func expandMenubar(activatingApp: Bool = true, userInitiated: Bool = false, revealAlwaysHidden: Bool = false) {
        NSLog("Bar: expand asked (userInitiated \(userInitiated), revealAlwaysHidden \(revealAlwaysHidden), state \(menuBarEngine.state), pointerInBar \(isMouseInMenuBar))")
        guard self.isCollapsed else {return}
        cancelPendingDeactivation()
        #if HIDDENBAR_NATIVE_VISIBILITY
        // Read before the engine expands: it is what the bar hid until now.
        let hiddenBundles = userInitiated ? menuBarEngine.hiddenSectionBundles : []
        #endif
        // The arrow is the control. It becomes the expanded glyph before the
        // allow-list brings the other icons back.
        if let button = btnExpandCollapse.button {
            button.image = Assets.collapseImage
        }
        if revealAlwaysHidden {
            Preferences.areSeparatorsHidden = false
            menuBarEngine.updateAlwaysHiddenSection(
                enabled: Preferences.alwaysHiddenSectionEnabled, separatorHidden: false)
        } else {
            Preferences.areSeparatorsHidden = true
            menuBarEngine.updateAlwaysHiddenSection(
                enabled: Preferences.alwaysHiddenSectionEnabled, separatorHidden: true)
        }
        menuBarEngine.expand()
        autoCollapseAttempts = 0
        pointerVisitedBarSinceExpand = isMouseInMenuBar
        cancelPointerLeft()
        popupGuard.reset()
        loggedCollapseHolds.removeAll()
        autoCollapseIfNeeded()
        if activatingApp && wantsFullBar {
            NSApp.setActivationPolicy(.regular)
            FullBarActivation.activate(NSApp)
        }
        #if HIDDENBAR_NATIVE_VISIBILITY
        presentationController?.barExpanded()
        if userInitiated {
            SystemOverflowNotice.shared.checkAfterExpand(hiddenBundles: hiddenBundles,
                                                         isExpanded: { [weak self] in !(self?.isCollapsed ?? true) })
        }
        #endif
    }
    
    @objc private func syncActivationPolicyWithFullStatusBar() {
        guard !isFullBarHeld else { return }
        cancelPendingDeactivation()
        setMainMenuTitlesHidden(false)
        let wantsRegular = wantsFullBar && !isCollapsed
        let policy: NSApplication.ActivationPolicy = wantsRegular ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        let keyWindow = NSApp.isActive ? NSApp.keyWindow : nil
        NSApp.setActivationPolicy(policy)
        if wantsRegular {
            FullBarActivation.activate(NSApp)
        } else if let keyWindow {
            DispatchQueue.main.async { keyWindow.bringToFront() }
        }
    }

    // The active half of a Shift-click: the bar becomes the app's own, so the
    // frontmost app's menus give way.
    // macOS 27 only grants activation to the app the user just interacted with,
    // which is why this runs from the click and never at launch.
    private func adoptFullBarPolicy() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        // The bar is the app's own now, so the left side would show this app's
        // menus. The point of the hold is the icons, so every title goes: the
        // items stay in the menu, which keeps their shortcuts working.
        setMainMenuTitlesHidden(true)
        // Cooperative activation: the system keeps the front app's bar unless it
        // counts the click as one on us.
        FullBarActivation.activate(NSApp)
    }

    // The inactive half of a Shift-click: the bar goes back to the front app and
    // the app stops looking like a regular one.
    private func leaveFullBarPolicy() {
        NSLog("FullBar: leaving the bar (policy \(NSApp.activationPolicy().rawValue), active \(NSApp.isActive))")
        setMainMenuTitlesHidden(false)
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
        if NSApp.isActive {
            NSApp.deactivate()
        }
        // deactivate() lands on a later turn, so the state is read back then: a
        // deactivation macOS refused would keep the bar the app's own.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            NSLog("FullBar: after leaving (policy \(NSApp.activationPolicy().rawValue), active \(NSApp.isActive), held \(self?.isFullBarHeld ?? false))")
        }
    }

    // Titles of the app's own menu, hidden while the bar is held. Hiding an item
    // leaves its submenu and key equivalents in place, unlike emptying the menu,
    // so Quit and Preferences keep working from the keyboard.
    private func setMainMenuTitlesHidden(_ hidden: Bool) {
        guard let menu = NSApp.mainMenu else { return }
        for item in menu.items where item.isHidden != hidden {
            item.isHidden = hidden
        }
        NSLog("FullBar: menu titles \(hidden ? "hidden" : "shown") (\(menu.items.count) items, policy \(NSApp.activationPolicy().rawValue))")
    }

    // Shift-click on the arrow: the app switches between active and inactive and
    // nothing else. No section is shown or hidden and the bar keeps its state.
    private func toggleFullBar() {
        guard !isFullBarHeld && !NSApp.isActive else {
            NSLog("FullBar: leaving the active state (held \(isFullBarHeld), active \(NSApp.isActive), policy \(NSApp.activationPolicy().rawValue))")
            isFullBarHeld = false
            leaveFullBarPolicy()
            return
        }
        NSLog("FullBar: taking the active state (held \(isFullBarHeld), active \(NSApp.isActive), policy \(NSApp.activationPolicy().rawValue))")
        isFullBarHeld = true
        adoptFullBarPolicy()
        NSLog("FullBar: asked for the bar (policy \(NSApp.activationPolicy().rawValue), active \(NSApp.isActive))")
        // A refused activation must not leave the `.regular` policy and its Dock
        // icon behind: nothing else would end the hold then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, self.isFullBarHeld, !NSApp.isActive else { return }
            NSLog("FullBar: the activation was refused; dropping the hold")
            self.isFullBarHeld = false
            self.leaveFullBarPolicy()
        }
    }

    // The focus the app asked for is gone, so the bar is not its own any more:
    // hand back the policy, or the Dock icon would stay for the whole session.
    @objc private func resignFullBar() {
        guard isFullBarHeld else { return }
        isFullBarHeld = false
        leaveFullBarPolicy()
    }

    // Becoming the active app gives macOS the bar, and the restriction the engine
    // holds stops naming any app but this one, so every other icon leaves it. The
    // same list goes back at once, and once more after the system has finished
    // that re-own, so the sections stay exactly where the user left them.
    @objc private func adoptHeldPresentationOnActivation() {
        NSLog("FullBar: became active, engine \(menuBarEngine.state); handing the held list back")
        menuBarEngine.reapplyHeldPresentation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self = self, NSApp.isActive else { return }
            NSLog("FullBar: handing the held list back again (engine \(self.menuBarEngine.state))")
            self.menuBarEngine.reapplyHeldPresentation()
        }
    }

    private func syncAutoHideState() -> Bool {
        let enabled = Preferences.isAutoHide
        if enabled && !wasAutoHideEnabled { autoCollapseAttempts = 0 }
        wasAutoHideEnabled = enabled
        return enabled
    }

    private func autoCollapseIfNeeded() {
        guard syncAutoHideState(), !isCollapsed, !menuBarEngine.isHidingBlockedByOS,
              autoCollapseAttempts < Self.autoCollapseAttemptLimit else {
            timer?.invalidate()
            timer = nil
            return
        }

        startTimerToAutoHide()
    }

    // What holds an auto-collapse back besides the pointer sitting in the menu bar.
    // A popup hanging from the menu bar (#319) defers for up to 10 minutes; the
    // window list is read last, only when nothing else defers.
    private var defersCollapseApartFromPointer: Bool {
        return holdsCollapse("AutoCollapse: holding for the Settings window", if: isPreferencesWindowVisible)
            || holdsCollapse("AutoCollapse: holding for the new-apps prompt", if: arrivalsPromptIsShown)
            || holdsCollapse("AutoCollapse: holding for Notification Center", if: menuBarEngine.defersAutoCollapse)
            || holdsCollapse("AutoCollapse: holding for the palette", if: isRevealingForPalette)
            || popupGuard.defersCollapse()
    }

    // Holds already logged since the bar last expanded, so a hold that lasts
    // many timer fires logs once. The line is a StaticString and goes to the
    // public log: only the reason, never window titles.
    private var loggedCollapseHolds = Set<String>()

    // The condition is evaluated lazily, so the order and short-circuit of the
    // callers do not change.
    private func holdsCollapse(_ line: StaticString, if condition: @autoclosure () -> Bool) -> Bool {
        guard condition() else { return false }
        if loggedCollapseHolds.insert("\(line)").inserted {
            AppLog.publicLine(line)
        }
        return true
    }

    // The palette has an app's menu open that it allowed for a moment.
    private var isRevealingForPalette: Bool {
        #if HIDDENBAR_NATIVE_VISIBILITY
        return paletteSession?.isActive ?? false
        #else
        return false
        #endif
    }

    private func startTimerToAutoHide() {
        timer?.invalidate()
        self.timer = scheduleAutoHide(Preferences.numberOfSecondForAutoHide) { [weak self] in
            guard let self = self, Preferences.isAutoHide else { return }
            // Don't yank the bar shut mid-interaction: while the pointer is in the
            // menubar (hovering, clicking, dragging icons), defer and re-arm.
            // Intentionally unbounded; each re-arm invalidates the previous timer,
            // so deferral never accumulates timers. Notification Center opened
            // from the clock collapses the bar itself once it closes. A popup
            // hanging from the menu bar (#319) defers too, for up to 10 minutes;
            // the window list is read last, only when nothing else defers.
            let shouldDefer = self.autoHideDeferral?()
                ?? (self.holdsCollapse("AutoCollapse: holding for the pointer in the menu bar", if: self.isMouseInMenuBar)
                    || self.defersCollapseApartFromPointer)
            if shouldDefer {
                self.startTimerToAutoHide()
            } else {
                self.collapseMenuBar(automatic: true)
            }
        }
    }
    
    // Built fresh on every presentation so titles match current prefs.
    private func contextMenuEntries() -> [StatusBarMenuEntry] {
        var entries: [StatusBarMenuEntry] = []

        if NotchOverflowSupport.isAvailableNow && Preferences.notchOverflowEnabled {
            entries.append(.action("Show Notch Items".localized) { [weak self] in
                self?.showNotchOverflow()
            })
            entries.append(.separator)
        }

        #if HIDDENBAR_NATIVE_VISIBILITY
        if MenuBarEngineFactory.usesNativeEngine(),
           Preferences.findHiddenIconShortcut != nil {
            let shortcut = StatusBarGlassMenuController.shortcutLabel(
                HotKeyRegistry.shared.shortcut(for: UserDefaults.Key.findHiddenIconShortcut))
            entries.append(.action("Find a Hidden Icon...".localized, shortcut: shortcut) { [weak self] in
                self?.togglePalette()
            })
        }
        #endif

        entries.append(.action("Preferences...".localized, shortcut: "⌘P") { [weak self] in
            self?.openPreferenceViewControllerIfNeeded()
        })

        if menuBarEngine.offersShowEverything {
            entries.append(.action("Show Everything".localized) { [weak self] in
                self?.showEverything()
            })
        }

        let toggleAutoHideTitle = Preferences.isAutoHide ? "Disable Auto Collapse" : "Enable Auto Collapse"
        entries.append(.action(toggleAutoHideTitle.localized, shortcut: "⌘T") { [weak self] in
            self?.toggleAutoHide()
        })

        #if HIDDENBAR_NATIVE_VISIBILITY
        if let presentation = presentationController {
            entries.append(.separator)
            let shortcut = StatusBarGlassMenuController.shortcutLabel(
                HotKeyRegistry.shared.shortcut(for: UserDefaults.Key.presentationShortcut))
            entries.append(.action(presentation.menuTitle, shortcut: shortcut) { [weak self] in
                self?.togglePresentationMode()
            })
            entries.append(.separator)
        }
        #endif

        #if !HIDDENBAR_NATIVE_VISIBILITY
        if MacOS27Notice.shared.makeMenuItem() != nil {
            entries.append(.action("macOS 27: get the working version...".localized) {
                MacOS27Notice.shared.showFromSettings()
            })
        }
        #endif

        #if HIDDENBAR_SPARKLE
        entries.append(.action("Check for Updates...".localized) {
            UpdateController.shared.checkForUpdates()
        })
        #endif

        entries.append(.separator)
        entries.append(.action("Quit".localized, shortcut: "⌘Q") {
            NSApp.terminate(nil)
        })

        return entries
    }

    @objc func updateAutoHide() {
        autoCollapseIfNeeded()
    }
    
    @objc func openPreferenceViewControllerIfNeeded() {
        Util.showPrefWindow()
    }

    @objc func showNotchOverflow() {
        guard notchOverflowController.ensureAccessibility() else { return }
        guard !isWaitingForNotchItems else { return }
        let showList = { [weak self] in
            guard let self else { return }
            self.isShowingOwnMenu = true
            defer { self.isShowingOwnMenu = false }
            self.notchOverflowController.showOverflowMenuFromSeparator(near: self.btnExpandCollapse)
        }
        guard isCollapsed else {
            DispatchQueue.main.async(execute: showList)
            return
        }
        // Collapsed, every hidden icon is parked off screen: none would be
        // listed, and a parked icon's own menu opens off screen. Expand first
        // and list once the item windows stop moving, for at most 1 s; an icon
        // read mid-slide would be left out.
        isWaitingForNotchItems = true
        let baseline = NotchOverflowController.statusWindowSnapshot()
        menuBarEngine.userChangedBar()
        expandMenubar(userInitiated: true)
        FrameStabilityPoller(
            sample: NotchOverflowController.statusWindowSnapshot,
            after: { delay, step in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: step) }
        ).run(from: baseline) { [weak self] _ in
            self?.isWaitingForNotchItems = false
            showList()
        }
    }
    
    @objc func toggleAutoHide() {
        Preferences.isAutoHide.toggle()
    }

    #if HIDDENBAR_NATIVE_VISIBILITY
    // The shortcut, the arrow menu item and the debug hook all run this.
    @objc func togglePresentationMode() {
        presentationController?.toggle()
    }
    #endif

    // Expands the bar with the always-hidden section shown, until the next
    // collapse hides it again. The way back to icons lost there (#242).
    @objc func showEverything() {
        menuBarEngine.userChangedBar()
        if isCollapsed {
            expandMenubar(revealAlwaysHidden: true)
        } else {
            Preferences.areSeparatorsHidden = false
            menuBarEngine.updateAlwaysHiddenSection(
                enabled: Preferences.alwaysHiddenSectionEnabled, separatorHidden: false)
            menuBarEngine.expand()
        }
    }
}


#if HIDDENBAR_NATIVE_VISIBILITY
//MARK: - Type-to-find palette
extension StatusBarController {
    // The shortcut and the arrow's menu item both land here.
    func togglePalette() {
        guard MenuBarEngineFactory.usesNativeEngine() else { return }
        palette.toggle()
    }

    @objc private func findHiddenIcon() {
        palette.show()
    }

    // The arrow menu's way in, shown only while the shortcut is set: unset, the
    // feature is off.
    fileprivate func makeFindHiddenIconMenuItem() -> NSMenuItem? {
        guard MenuBarEngineFactory.usesNativeEngine(), let shortcut = Preferences.findHiddenIconShortcut else { return nil }
        let item = NSMenuItem(title: "Find a Hidden Icon...".localized, action: #selector(findHiddenIcon), keyEquivalent: "")
        item.target = self
        if let key = shortcut.characters?.lowercased(), key.count == 1 {
            item.keyEquivalent = key
            var mask: NSEvent.ModifierFlags = []
            if shortcut.command { mask.insert(.command) }
            if shortcut.option { mask.insert(.option) }
            if shortcut.control { mask.insert(.control) }
            if shortcut.shift { mask.insert(.shift) }
            item.keyEquivalentModifierMask = mask
        }
        return item
    }

    /// What the palette reads each time it opens or refreshes. While presenting it
    /// carries the sensitive apps, which the palette leaves out of its list.
    func paletteEnvironment() -> PaletteEnvironment {
        return PaletteEnvironment(accessibilityTrusted: !AccessibilityPermission.shared.isMissing,
                                  engineAvailable: menuBarEngine.state != .unavailable,
                                  pinsSections: Preferences.pinnedSectionsEnabled,
                                  hiddenWhilePresenting: isPresenting ? Preferences.presentationSensitiveApps : [])
    }

    fileprivate func makePalette() -> PaletteController {
        let session = PaletteRevealSession(
            now: { ProcessInfo.processInfo.systemUptime },
            after: { delay, step in DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: step) },
            allow: { [weak self] bundle, done in
                guard let self = self else { return done(.unavailable) }
                self.menuBarEngine.allowTemporarily(bundle, completion: done)
            },
            press: { bundle, done in PaletteItemPresser.press(bundle: bundle, completion: done) },
            menuIsOpen: { PaletteItemPresser.isMenuOpen(bundle: $0) },
            appIsActive: { PaletteItemPresser.isActive(bundle: $0) },
            restore: { [weak self] in self?.menuBarEngine.endTemporaryAllow() })
        paletteSession = session
        let host = PaletteHost(
            environment: { [weak self] in self?.paletteEnvironment() ?? PaletteEnvironment(accessibilityTrusted: false, engineAvailable: false) },
            arrowFrame: { [weak self] in self?.btnExpandCollapse.button?.window?.frame },
            open: { bundle, done in session.open(bundle: bundle, completion: done) },
            move: { section, bundle in
                PinnedSectionEdits.set(section, for: bundle, in: UserDefaultsPinnedSections(), repositions: true)
            },
            openAccessibilitySettings: { AccessibilityPermission.openSystemSettings() },
            openMenuBarApps: {
                Util.showPrefWindow()
                PreferencesWindowController.shared.select(.menuBarApps)
            })
        return PaletteController(host: host)
    }
}
#endif

//MARK: - Alway hide feature
extension StatusBarController {
    private func setupAlwayHideStatusBar() {
        NotificationCenter.default.addObserver(self, selector: #selector(alwaysHiddenSectionToggled), name: .alwayHideToggle, object: nil)
        // Do not apply an expanded hold here: collapseAtLaunch follows, and a
        // refresh would race it so the bar never starts collapsed.
        toggleStatusBarIfNeeded(refreshExpanded: false)
    }

    // Turning the section on keeps always-hidden icons tucked until Option-click
    // (same as a normal collapse). Option-click shows the translucent bar so it
    // can be ⌘-dragged; a plain expand only reveals the regular hidden section (#224).
    @objc private func alwaysHiddenSectionToggled() {
        if Preferences.alwaysHiddenSectionEnabled {
            Preferences.areSeparatorsHidden = true
        }
        toggleStatusBarIfNeeded()
    }

    @objc private func alwaysHiddenControlPressed(sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        // Right-click is handled by `rightClickMonitor`, not sendAction.
        if event?.type == .rightMouseDown || event?.type == .rightMouseUp { return }
        // A real left click is owned by `trackControlClick`, which acts on the
        // release. This action then only answers accessibility presses.
        if event != nil && (pendingTimestamp != nil || pressAlreadyHandled) { return }
        // An accessibility press carries no press event: the live flags are all
        // there is to tell Option from a plain click.
        if isOptionHeld(pressModifiers: event?.modifierFlags ?? [],
                        releaseModifiers: NSEvent.modifierFlags) {
            toggleForceHiddenReveal()
        } else {
            hideAlwaysHiddenSection()
        }
    }

    // A plain click on the always-hidden control tucks the section it sits in. That
    // is a hide, so it waits for the release like any other hide.
    private func hideAlwaysHiddenSection() {
        guard !Preferences.areSeparatorsHidden else { return }
        hideSeparators()
    }

    // Option-click on the always-hidden control asks for more instead of less: the
    // force-hidden icons beyond that section come back too, until the next expand.
    // Another Option-click puts them away again.
    private func toggleForceHiddenReveal() {
        // The control is only on the bar while its own section shows; the guard
        // keeps a stray press from revealing icons over a collapsed bar.
        guard !isCollapsed, !Preferences.areSeparatorsHidden else { return }
        menuBarEngine.userChangedBar()
        menuBarEngine.setForceHiddenRevealed(!menuBarEngine.isForceHiddenRevealed)
    }

    private func toggleStatusBarIfNeeded(refreshExpanded: Bool = true) {
        if Preferences.alwaysHiddenSectionEnabled {
            if let existing = self.btnAlwaysHidden {
                NSStatusBar.system.removeStatusItem(existing)
            }
            self.btnAlwaysHidden = NSStatusBar.system.statusItem(withLength: 0)
            if let button = btnAlwaysHidden?.button {
                button.image = self.imgIconLine
                button.appearsDisabled = true
                // While the always-hidden section is showing, a click on this
                // control tucks it again (same as Option-click on the arrow).
                button.target = self
                button.action = #selector(alwaysHiddenControlPressed(sender:))
                button.sendAction(on: [.leftMouseDown])
            }
            if AppDefaults.allowsHostSideEffects {
                // isVisible is persisted under this name. A false value is a
                // removal, and macOS restores it on the next launch, so the
                // control stays off the bar. Clear that, then let the engine
                // decide whether the section is open.
                self.btnAlwaysHidden?.autosaveName = nil
                self.btnAlwaysHidden?.autosaveName = "hiddenbar_terminate"
            }
            self.btnAlwaysHidden?.isVisible = true
            // Last, so the engine decides whether the new item stays in the bar.
            menuBarEngine.updateAlwaysHiddenSection(
                enabled: true,
                separatorHidden: Preferences.areSeparatorsHidden,
                refreshExpanded: refreshExpanded)
        } else {
            if let existing = self.btnAlwaysHidden {
                NSStatusBar.system.removeStatusItem(existing)
            }
            self.btnAlwaysHidden = nil
            menuBarEngine.updateAlwaysHiddenSection(
                enabled: false, separatorHidden: true, refreshExpanded: refreshExpanded)
        }
    }
}

#if DEBUG
//MARK: - Test hooks (Debug builds only)
// Scripted verification on a Mac that is in use: commands arrive as a
// distributed notification, so a harness drives the app with no pointer or key
// input. Never compiled into Release builds.
//
//   name: com.dwarvesv.minimalbar.debug.command
//   userInfo: command, argument (optional), out (path for dump-state JSON)
extension StatusBarController {
    static let debugCommandNotification = Notification.Name("com.dwarvesv.minimalbar.debug.command")

    fileprivate func installDebugHooks() {
        DistributedNotificationCenter.default().addObserver(self,
                                                            selector: #selector(handleDebugCommand(_:)),
                                                            name: Self.debugCommandNotification,
                                                            object: nil,
                                                            suspensionBehavior: .deliverImmediately)
        NSLog("DebugHooks: listening for \(Self.debugCommandNotification.rawValue)")
    }

    @objc private func handleDebugCommand(_ note: Notification) {
        guard let command = note.userInfo?["command"] as? String else { return }
        let argument = note.userInfo?["argument"] as? String
        NSLog("DebugHooks: \(command) \(argument ?? "")")
        switch command {
        case "collapse":
            menuBarEngine.userChangedBar()
            collapseMenuBar()
        case "expand":
            menuBarEngine.userChangedBar()
            expandMenubar()
        case "toggle":
            expandCollapseIfNeeded()
        case "full-bar":
            // What Shift-click on the arrow runs: the active/inactive switch,
            // and nothing else.
            toggleFullBar()
        case "toggle-always-hidden":
            // What Option-click on the arrow runs.
            showHideSeparatorsAndAlwayHideArea()
        case "always-hidden-section":
            // What the Preferences checkbox runs.
            Preferences.alwaysHiddenSectionEnabled = argument == "on"
        case "full-menu-bar":
            // What the Preferences checkbox runs.
            Preferences.useFullStatusBarOnExpandEnabled = argument == "on"
        case "boundary":
            NativeVisibilityEngine.debugBoundaryX = argument.flatMap(Double.init).map { CGFloat($0) }
            menuBarEngine.invalidateLayout()
        case "always-hidden-boundary":
            NativeVisibilityEngine.debugAlwaysHiddenX = argument.flatMap(Double.init).map { CGFloat($0) }
            menuBarEngine.invalidateLayout()
        case "install-location-check":
            NativeVisibilityEngine.debugChecksInstallLocation = argument == "on"
        case "pinned-sections":
            // What the Preferences checkbox runs.
            Preferences.pinnedSectionsEnabled = argument == "on"
        case "pin":
            // What a Preferences "Menu bar apps" row runs: "<bundle id>=visible|hidden|alwaysHidden".
            let parts = (argument ?? "").components(separatedBy: "=")
            let sections: [String: MenuBarSection] = ["visible": .visible, "hidden": .hidden, "alwaysHidden": .alwaysHidden]
            if parts.count == 2, let section = sections[parts[1]] {
                PinnedSectionEdits.set(section, for: parts[0], in: UserDefaultsPinnedSections(), repositions: true)
            }
        case "reset-pinned":
            // What the Preferences "Reset all to visible" button runs.
            PinnedSectionEdits.resetAllToVisible(in: UserDefaultsPinnedSections())
        case "drag-lock":
            // What a Menu Bar Apps row's "Ignore drags" checkbox runs: "<bundle id>=on|off".
            let parts = (argument ?? "").components(separatedBy: "=")
            if parts.count == 2 {
                LiveMenuBarAppsStore().setIgnoresDrags(parts[1] == "on", for: parts[0])
            }
        case "settings":
            // Shows Settings on a tab without activating the app: "<tab>[,light|dark][,<bundle id>]",
            // the bundle's Menu Bar Apps row scrolled into view; "close" closes it.
            debugShowSettings(argument ?? "")
        case "show-everything":
            // What the arrow menu's "Show Everything" runs.
            showEverything()
        case "show-notch-items":
            // What the arrow menu's "Show Notch Items" runs.
            showNotchOverflow()
        case "click-clock":
            debugClickClock(pressingWithAX: argument == "ax")
        case "present":
            // What the shortcut and the arrow menu item run: "on", "off" or "toggle".
            #if HIDDENBAR_NATIVE_VISIBILITY
            switch argument {
            case "on": presentationController?.start()
            case "off": presentationController?.stop()
            default: presentationController?.toggle()
            }
            #endif
        case "reveal-sim":
            // What a real scroll, click or shake runs: "scroll", "scroll-up", "click" or "shake".
            revealController.simulate(argument ?? "")
        case "arrivals-inject":
            // Asks about a bundle as if a read had just found it: "<bundle id>".
            if let argument { debugArrivalsInject(argument) }
        case "arrivals-answer":
            // What a prompt button runs: "<bundle id>=show|hide".
            debugArrivalsAnswer(argument ?? "")
        case "arrivals-prompt":
            // Opens the prompt under the arrow, as a click on it does while something waits.
            showArrivalsIfWaiting()
        case "dump-state":
            break
        case "palette-open", "palette-query", "palette-select", "palette-activate", "palette-close":
            debugPalette(command, argument: argument)
        case "dump-inventory":
            // The menu-bar app catalog as JSON in `out`, instead of the state dump.
            debugWriteInventory(to: note.userInfo?["out"] as? String)
            return
        default:
            NSLog("DebugHooks: unknown command \(command)")
        }
        if let out = note.userInfo?["out"] as? String {
            debugWriteState(to: out)
        }
    }

    // Ordered front without activating, so the user's frontmost app keeps the
    // keyboard; drawn as the key window, as the snapshots are.
    private func debugShowSettings(_ argument: String) {
        let parts = argument.components(separatedBy: ",")
        let controller = PreferencesWindowController.shared
        guard let window = controller.window as? SettingsWindow else { return }
        if parts[0] == "close" {
            window.drawsAsKey = false
            return window.close()
        }
        if let tab = SettingsTab(rawValue: parts[0]) {
            controller.select(tab, animate: false)
        }
        let appearances: [String: NSAppearance.Name] = ["light": .aqua, "dark": .darkAqua]
        window.appearance = parts.count > 1 ? appearances[parts[1]].flatMap { NSAppearance(named: $0) } : nil
        window.drawsAsKey = true
        window.orderFrontRegardless()
        if parts.count > 2, let row = Self.debugView(in: window.contentView,
                                                     identifier: MenuBarAppsSettingsViewController.lockIdentifier(for: parts[2])) {
            row.scrollToVisible(row.bounds)
        }
        window.display()
    }

    static func debugView(in view: NSView?, identifier: String) -> NSView? {
        guard let view else { return nil }
        if view.identifier?.rawValue == identifier { return view }
        return view.subviews.lazy.compactMap { debugView(in: $0, identifier: identifier) }.first
    }

    // A click on the clock without moving the pointer: the mouse-down/up pair is
    // posted to MenuBarAgent's process only, then the engine's clock-click
    // handler runs exactly as its global mouse monitor would call it.
    // With "ax", the engine replays the press with AXPress, which opens the panel.
    private func debugClickClock(pressingWithAX: Bool) {
        guard let (pid, clock) = Self.debugClock() else {
            return NSLog("DebugHooks: clock not found")
        }
        let center = CGPoint(x: clock.midX, y: clock.midY)
        Self.debugPostClick(at: center, toPid: pid)
        (menuBarEngine as? NativeVisibilityEngine)?.debugClockClicked(at: center, postingTo: pid, pressingWithAX: pressingWithAX)
    }

    static func debugPostClick(at point: CGPoint, toPid pid: pid_t) {
        guard let source = CGEventSource(stateID: .privateState) else { return }
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { return }
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.postToPid(pid)
        }
    }

    static func debugClock() -> (pid_t, CGRect)? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first else { return nil }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
        }
        func children(_ element: AXUIElement) -> [AXUIElement] {
            return value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        guard let bar = value(app, "AXExtrasMenuBar") else { return nil }
        for group in children(bar as! AXUIElement) {
            for item in [group] + children(group) where value(item, "AXIdentifier") as? String == "com.apple.menuextra.clock" {
                if let frame = AccessibilityMenuBarInventory.frame(of: item) {
                    return (agent.processIdentifier, frame)
                }
            }
        }
        return nil
    }

    // The palette hooks (direct build): "palette-open" shows it on the display with
    // the pointer without activating the app, "palette-query <text>" types for you,
    // "palette-select <bundle id>" moves the selection, "palette-activate
    // open|keep|hide" is Return, Command-Return or Option-Return, "palette-close".
    private func debugPalette(_ command: String, argument: String?) {
        #if HIDDENBAR_NATIVE_VISIBILITY
        switch command {
        case "palette-open": palette.show(query: argument ?? "")
        case "palette-query": palette.setQuery(argument ?? "")
        case "palette-select": palette.select(bundle: argument ?? "")
        case "palette-activate":
            let actions: [String: PaletteKeyAction] = ["open": .open, "keep": .keepShown, "hide": .alwaysHide]
            palette.perform(actions[argument ?? "open"] ?? .open)
        default: palette.close()
        }
        #else
        NSLog("DebugHooks: the palette is a direct-build feature")
        #endif
    }

    private func debugWriteInventory(to path: String?) {
        guard let path else { return NSLog("DebugHooks: dump-inventory needs --out") }
        #if HIDDENBAR_NATIVE_VISIBILITY
        let data = try? MenuBarItemCatalog.shared.debugJSON()
        #else
        // The catalog is a direct-build feature; say so rather than leave the caller waiting.
        let data = try? JSONSerialization.data(withJSONObject: ["entries": [], "arrivals": [], "available": false] as [String: Any],
                                               options: [.prettyPrinted, .sortedKeys])
        #endif
        do {
            try (data ?? Data()).write(to: URL(fileURLWithPath: path))
        } catch {
            NSLog("DebugHooks: cannot write inventory: \(error.localizedDescription)")
        }
    }

    private func debugWriteState(to path: String) {
        let policies: [NSApplication.ActivationPolicy: String] = [.regular: "regular", .accessory: "accessory", .prohibited: "prohibited"]
        var state: [String: Any] = [
            "engine": String(describing: type(of: menuBarEngine)),
            "state": String(describing: menuBarEngine.state),
            "activationPolicy": policies[NSApp.activationPolicy()] ?? "unknown",
            // The two readings that tell whether a full-bar expansion was really
            // granted: macOS 27 may keep the front app's bar despite the policy.
            "isActive": NSApp.isActive,
            "frontmostBundle": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none",
            "useFullStatusBarOnExpand": Preferences.useFullStatusBarOnExpandEnabled,
            "fullBarHeld": isFullBarHeld,
            "alwaysHiddenSectionEnabled": Preferences.alwaysHiddenSectionEnabled,
            "areSeparatorsHidden": Preferences.areSeparatorsHidden,
            "alwaysHiddenItemVisible": btnAlwaysHidden?.isVisible ?? false,
            "arrowFrame": btnExpandCollapse.button?.window.map { NSStringFromRect($0.frame) } ?? "none",
            "alwaysHiddenSeparatorFrame": btnAlwaysHidden?.button?.window.map { NSStringFromRect($0.frame) } ?? "none",
            "writtenAt": Date().timeIntervalSince1970
        ]
        if let engine = menuBarEngine as? NativeVisibilityEngine {
            state.merge(engine.debugState) { $1 }
        }
        state.merge(revealController.debugState) { $1 }
        state.merge(debugArrivalsState) { $1 }
        #if HIDDENBAR_NATIVE_VISIBILITY
        state["palette"] = palette.debugState
        state["paletteSession"] = paletteSession?.debugState ?? ["active": false]
        #endif
        do {
            let data = try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path))
        } catch {
            NSLog("DebugHooks: cannot write state: \(error.localizedDescription)")
        }
    }
}
#endif

//MARK: - Arrivals
// Kept apart from the rest of the controller: it is the only part of this file
// the arrivals inbox touches.
extension StatusBarController {
    fileprivate func startArrivals() {
        #if HIDDENBAR_NATIVE_VISIBILITY
        guard MenuBarEngineFactory.usesNativeEngine() else { return }
        ArrivalsController.shared.start()
        arrivalsObserver = NotificationCenter.default.addObserver(forName: .arrivalsChanged, object: nil, queue: .main) { [weak self] _ in
            self?.syncArrivalsDot()
        }
        syncArrivalsDot()
        #endif
    }

    fileprivate func syncArrivalsDot() {
        #if HIDDENBAR_NATIVE_VISIBILITY
        ArrivalsArrowDot.sync(on: btnExpandCollapse.button, visible: !ArrivalsController.shared.pending.isEmpty)
        #endif
    }

    fileprivate func showArrivalsIfWaiting() {
        #if HIDDENBAR_NATIVE_VISIBILITY
        arrivalsPresenter.present(from: btnExpandCollapse.button)
        #endif
    }

    // The arrivals prompt and the presentation note hang from the arrow.
    // The glass context menu is separate: right-click toggles it without
    // closing-then-reopening through this path.
    fileprivate func closeArrowPopovers() {
        noHideNotice?.close()
        #if HIDDENBAR_NATIVE_VISIBILITY
        arrivalsPresenter.close()
        presentationController?.closeNote()
        #endif
    }

    fileprivate var arrivalsPromptIsShown: Bool {
        #if HIDDENBAR_NATIVE_VISIBILITY
        return arrivalsPresenter.isShown
        #else
        return false
        #endif
    }
}

//MARK: - Agent fallback icon
// macOS 27.3+ keeps a menu bar icon for the Protection Override agent, and the
// Settings switch is the only way to remove it. Applied here, with the arrow,
// so the write lands once the menu bar exists; the switch's own setter applies
// it every time the user flips it.
extension StatusBarController {
    fileprivate func watchAgentIcon() {
        #if HIDDENBAR_NATIVE_VISIBILITY
        AgentIconHider.shared.apply()
        agentIconObserver = NotificationCenter.default.addObserver(
            forName: .prefsChanged, object: nil, queue: .main) { _ in
            AgentIconHider.shared.apply()
        }
        #endif
    }

    // The Live Activity pill is the other macOS 27 leftover the arrow cannot
    // hide (#610), so the same switch-and-observer shape covers it.
    fileprivate func watchLiveActivity() {
        #if HIDDENBAR_NATIVE_VISIBILITY
        LiveActivityHider.shared.apply()
        liveActivityObserver = NotificationCenter.default.addObserver(
            forName: .prefsChanged, object: nil, queue: .main) { _ in
            LiveActivityHider.shared.apply()
        }
        #endif
    }
}

#if DEBUG
extension StatusBarController {
    fileprivate func debugArrivalsInject(_ bundle: String) {
        #if HIDDENBAR_NATIVE_VISIBILITY
        ArrivalsController.shared.debugInject(bundle)
        #endif
    }

    fileprivate func debugArrivalsAnswer(_ argument: String) {
        #if HIDDENBAR_NATIVE_VISIBILITY
        let parts = argument.components(separatedBy: "=")
        let answers: [String: ArrivalAnswer] = ["show": .show, "hide": .hide, "always-hide": .alwaysHide]
        if parts.count == 2, let answer = answers[parts[1]] {
            ArrivalsController.shared.answer(parts[0], answer)
        }
        #endif
    }

    fileprivate var debugArrivalsState: [String: Any] {
        #if HIDDENBAR_NATIVE_VISIBILITY
        var state = ArrivalsController.shared.debugState
        state["arrivalsPromptShown"] = arrivalsPresenter.isShown
        state["arrivalsDot"] = btnExpandCollapse.button?.subviews.contains { $0 is ArrivalsArrowDot } ?? false
        return state
        #else
        return [:]
        #endif
    }
}
#endif
