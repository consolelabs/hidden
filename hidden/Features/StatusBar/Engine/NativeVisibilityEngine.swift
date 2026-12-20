//
//  NativeVisibilityEngine.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// macOS 27 hiding for the direct (non-App Store) build. Instead of inflating the
// separator, which macOS 27 ejects from the layout once it is too wide (#360),
// this reads which apps the user placed in each section and asks macOS to show
// only the allowed ones through the menu-bar visibility restriction behind
// assessment mode. macOS then hides the rest and reflows the bar itself, so the
// result does not depend on display width, the notch or the frontmost app's menus.
//
// The arrow is the boundary: apps left of it (LTR) are hidden, apps right of it
// stay visible. There is no regular separator: even at zero width macOS kept a
// gap for one. The always-hidden separator, when enabled, marks the third
// section; it shows while that section is shown so it can be ⌘-dragged, and is
// taken out of the bar while the section is hidden (collapsed, or expanded with
// "hide separators" on), where macOS has already removed everything it would
// separate. macOS puts it back where the user left it, which is what defines
// that section.
//
// Limits, all from what macOS 27 exposes:
// - Hiding is per app: an app with several icons hides or shows them together
//   (the most visible section wins).
// - macOS's own items (clock, Wi-Fi, Control Center...) are always kept visible:
//   Accessibility cannot tell them apart, so they cannot be mapped to sections.
//   SystemUIServer's legacy Menu Extras (Time Machine...) are the exception:
//   none was observed with a system item identifier, so they are sectioned
//   per bundle instead.
// - An app that turns Accessibility off (Little Snitch) cannot be placed: its
//   icons count as visible wherever they sit, like an app that never answers.
//   With pinned sections on, Settings › Icons can still hide it.
// - Sections are read only while nothing is hidden, because hidden items report
//   stale positions. They are re-read on the next collapse from an unrestricted
//   bar. An app that starts while something is hidden is not in the read, so it
//   gets the section it was last read in (remembered across launches), or the
//   visible one if it was never read, until that next read places it by where
//   macOS put its icon. With pinned sections a ⌘-drag is also read as soon as
//   it ends, from the apps the held restriction shows (`menuBarRearranged`).
// - The restriction is assessment mode, which makes macOS ignore the clock, so
//   Notification Center cannot open from it (#410). A click on the clock while
//   collapsed expands the bar, presses the clock, and collapses again once the
//   panel closes (NotificationCenterSession in MenuBarClock).
// - Assessment mode also hides the capsule naming the app that uses the
//   microphone or camera (#432, #437; the dot in the screen corner stays). No
//   other restriction origin filters icons (measured on 27.0), so when a
//   microphone or camera turns on, the bar is expanded once to show it (a
//   Preferences option, on by default). Hiding is never blocked: apps such as
//   dictation tools keep the microphone open all day, so a collapse while
//   capture continues hides as usual, and only the next start expands again.
// - Presentation mode (F4) is a second allow-list held through the same
//   restriction: every app hidden, or the hidden section shown minus the
//   sensitive apps. Every change to what is held goes through `hold(whenBar:)`
//   and `reconcileHold()`, so no event (an app launch, a clock click, a capture
//   change) can swap the strict list back to the normal one. The restriction
//   hides the capsule naming the app that records, so presentation follows the
//   main bar's rule: it lifts once when a microphone or camera turns on, if
//   that switch is on, and the user may hide again at once. A capture already
//   running when the mode starts does not lift it, as it would not expand a
//   collapsed main bar. It lifts when the app quits (PresentationState).
// - macOS matches the allow-list only to apps it knows by bundle id, which
//   (measured on 27.2) it does for an app in an Applications folder but not for
//   one run from elsewhere (Downloads, a build folder): it hides that app's
//   icons although they are allowed, Hidden Bar's own arrow included, leaving no
//   arrow to expand with. Outside an Applications folder nothing is hidden.
//   Another app run from elsewhere (iStat Menus 7 from Application Support,
//   #521) is hidden the same way although it is allowed; Preferences lists it
//   with the system items macOS will not keep, and the opt-in keeps the bar
//   whole while one sits right of the arrow.
// Everything one held restriction allows besides Hidden Bar itself. Two holds are
// the same only when every part matches, so a swap between lists that name the
// same apps but different system items is not skipped.
struct NativeHold: Equatable {
    let systemItems: [Int]
    let bundles: [String]
}

final class NativeVisibilityEngine: MenuBarEngine {
    // Known MenuBarSystemModule tokens only (FancyTool-style). Do not dump
    // `0..<64`: a wide list plus an omitted Control Center token blanks the bar.
    static let systemItemsToKeep = MenuBarSystemModule.allCases.map(\.token)
    // Presentation mode keeps the same ids; the apps, which are what a
    // presentation must not show, are all hidden.
    static let presentationSystemItems = systemItemsToKeep

    private weak var items: MenuBarItemProvider?
    private let inventory: MenuBarInventoryProviding
    private let visibility: NativeVisibilityProviding
    private let clock: MenuBarClockProviding
    private let captureActivity: CaptureActivityMonitoring
    private let ownBundleIdentifier: String?
    private let itemFrame: (NSStatusItem) -> CGRect?
    private let displays: () -> [MenuBarDisplay]
    private let runningBundleIdentifiers: () -> Set<String>
    private let isLTR: () -> Bool
    private let runsFromApplicationsFolder: () -> Bool

    private let expandedLength: CGFloat = 16

    // .calibrating stands for "an activation is in flight".
    private(set) var state: MenuBarEngineState = .expanded {
        didSet {
            // A click held back while the activation or collapse ran goes out once it ends.
            if oldValue == .calibrating, state != .calibrating { scheduleHeldClockClick() }
        }
    }
    private(set) var layout: MenuBarLayout?
    // Latched when macOS refuses the restriction for good (VisibilityRestrictionRefusal).
    // Nothing the user does lifts it, so it holds until the app restarts.
    private(set) var isHidingBlockedByOS = false
    // Told about every read taken from an unrestricted bar, with the raw
    // inventory it came from, and the sections that read listed (apps that only
    // started are not in it). The app catalog listens here.
    var onUnrestrictedRead: ((MenuBarLayout, [MenuBarInventoryItem]) -> Void)?
    // The last read that listed every item, to fill in a read from an
    // overflowing menu bar. Kept across display changes: sections are per app.
    private var lastCompleteLayout: MenuBarLayout?
    /// Status bundles MenuBarAgent listed at the last unrestricted read.
    private var agentStatusBundlesAtLastRead: Set<String> = []
    private var lastInventorySnapshot: [MenuBarInventoryItem] = []
    /// Inventory item frames are valid only while this matches `connectionFingerprint()`.
    private var inventoryValidForDisplayFingerprint = MenuBarDisplay.connectionFingerprint()
    private var lastSystemVisibilityCheckUptime: TimeInterval = -1_000
    private var lastSystemVisibilityCheckItems: [String] = []
    private static let systemVisibilityCheckInterval: TimeInterval = 45
    // Set after one plausible arrow read this process. An empty Settings table
    // before that is not an answer: holding it would blank the bar at launch.
    private var didAcceptPlausibleLayout = false
    // The one follow-up read after a hide that ran before the arrow was placed.
    // Set once icons are hidden before the arrow is on the bar. A later read
    // sees the reflow, not the arrangement, so it must not rewrite sections.
    private var keepSavedSections = false
    /// Set while the read that follows a finished menu-bar drag is in flight.
    private var followMovedIconsOnNextRead = false

    private var assertion: NativeVisibilityAssertion?
    // What the held assertion allows besides Hidden Bar, and the generation it was
    // activated in, which stays current while nothing newer is in flight.
    private var assertionBundles: [String] = []
    private var assertionSystemItems: [Int] = NativeVisibilityEngine.systemItemsToKeep
    // The presentation list hides every app on purpose, so its empty app list is
    // a real state and not the stuck legacy force-hide one the cleanup in
    // `beginActivation` drops.
    private var assertionHoldsPresentation = false
    // The hold requested last and not landed yet, so a newer wish is compared
    // with it and not only with what is held.
    private var inFlightHold: NativeHold?
    // FancyTool-style: one activation in flight; later wishes wait and replace
    // each other so the last target always lands (generation cancel alone would
    // drop it).
    private var queuedHold: NativeHold?
    private var queuedKeepingHeldOnFailure = false
    private var queuedCompletion: ((Bool) -> Void)?
    private var assertionGeneration = 0
    // A new icon was placed while an activation was still in flight. Re-activate
    // once that one lands, or MenuBarAgent keeps the icon where it first appeared.
    private var owedLayoutRefresh = false
    private var heldLayoutRefreshWork: DispatchWorkItem?
    // Bumped whenever a pending activation must no longer win (an expand / release);
    // a late success is then invalidated straight away.
    private var generation = 0
    private var lastUnavailableReason: String?
    // The capture state last seen, so only a start expands the bar. Capture
    // already running at launch is not a start.
    private var isCaptureActive: Bool
    private let expandsWhenCaptureStarts: () -> Bool
    private let sensitiveApps: () -> Set<String>
    private var presentation = PresentationState()
    private var seenPhase: PresentationPhase = .off
    private var terminationObserver: (NotificationCenter, NSObjectProtocol)?
    // Told on the main queue whenever the phase changes; the capsule follows it.
    var onPresentationChange: ((PresentationPhase) -> Void)?

    private var alwaysHiddenEnabled = false
    // Matches #224 / registered defaults: tucked until Option-click reveals it.
    private var alwaysHiddenSeparatorHidden = true
    // The deepest reveal, asked for from the always-hidden control: force-hidden
    // icons join the expanded bar until the next expand or collapse.
    private var showsForceHidden = false
    /// Last plausible always-hidden separator frame. While the control is tucked
    /// (#224) its status item has no frame; without a cached boundary every icon
    /// left of the arrow reads as `.hidden` and used to corrupt pinned sections.
    private var lastAlwaysHiddenSeparatorFrame: CGRect?
    // Set by `setSeparatorsVisible`, the only place that takes the always-hidden
    // separator out of the bar and puts it back. A clock lift or a failed
    // activation can end with no restriction held and the separator still out.
    private var alwaysHiddenSeparatorTakenOut = false
    // Option-click showed the always-hidden control; tucking it again before the
    // next collapse hides the hidden section on an otherwise expanded bar.
    private var alwaysHiddenSeparatorRevealedThisExpansion = false
    private var tuckAlwaysHiddenOnNextExpandedHold = false

    // The one app the palette lets show, with the apps the held restriction
    // allowed before that.
    private var temporaryAllow: (bundle: String, before: [String])?

    // Where each app was last read, for apps that start while nothing can be read.
    private let sectionMemory: MenuBarSectionMemory
    // Apps that started since a read last listed them.
    private var launchedSinceRead: Set<String> = []
    private let workspaceNotifications: NotificationCenter?
    // Starts and quits of agent apps (no Dock icon), which NSWorkspace does
    // not post; most menu-bar apps are agents. Fed only with pinned sections on.
    private let agentLaunches: NotificationCenter?
    private var workspaceObservers: [(NotificationCenter, NSObjectProtocol)] = []

    static let launchReadWaits: [TimeInterval] = [1, 2, 7, 20, 60, 120, 240]
    var scheduleLaunchRead: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }
    var onLaunchRead: ((MenuBarLayout, [MenuBarInventoryItem]) -> Void)?
    private var launchReads: [String: Int] = [:]
    private var launchReadCount = 0

    // An overflowing read lists only the icons that fit the whole bar: macOS
    // keeps the rest out of Accessibility until a collapse makes room. An app
    // Hidden Bar never placed whose icon sat in that overflow was then left out
    // of the table and the catalog for good: it did not start since, so no
    // launch read follows, and every later collapse overflows the same way. So
    // once the collapse holds its restriction the bar is read again, at these
    // waits after the overflowing read (one read, the later waits only while
    // the restriction is not in place yet), and each app no read placed yet
    // that now shows an item goes through `launchRead`.
    static let overflowReadWaits: [TimeInterval] = [1, 2, 7]
    private var overflowReadToken = 0

    // Pinned sections (beta): with it on, the table decides each app's section.
    // A layout read discovers new apps and updates `observed`; ⌘-drag / Settings
    // edit the table. Off, sections come from positions as in v1.11.2.
    private let pinnedSections: MenuBarSectionMemory
    // The pins the user placed by hand. Those are intent; every other pin follows
    // the icon across the arrow. See `PinnedSectionResolver.resolve`.
    private let placedSections: MenuBarPlacedMemory
    private let systemSections: MenuBarSystemSectionMemory
    private let ignoredDrags: () -> Set<String>
    private let trailingPositions: () -> MenuBarTrailingPositions?
    private let pinsSections: () -> Bool
    // Reports a ⌘-drag in the menu bar, read at once (`menuBarRearranged`).
    private let rearrange: MenuBarRearrangeWatching

    // Items right of the arrow that the allow-list cannot keep visible: an item
    // whose owner has no bundle id, or a system extra no system item id covers
    // (Focus, Now Playing, User...) that macOS hid although Control Center's
    // bundle was allowed; those extras are remembered here. By default they are
    // hidden along with the rest, as before (Preferences lists them). Opting in
    // (`pausesHidingForUnkeepableItems`) keeps the whole bar shown instead.
    private var unkeepableSystemItems: Set<String> = []
    private let pausesHidingForUnkeepableItems: () -> Bool
    // The switch as `pauseHidingDidChange` last saw it, so an unrelated
    // preference change is told apart from a flip of this one.
    private var pauseWasOn: Bool
    // True while an alert of the app is on screen: the system's Accessibility
    // prompt would cover it, and the app has no Dock icon to bring it back.
    private let defersAuthorizationPrompt: () -> Bool
    // Hidden extras leave Accessibility only once the bar has reflowed.
    var scheduleVisibilityCheck: (@escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: $0)
    }

    init(items: MenuBarItemProvider,
         inventory: MenuBarInventoryProviding = AccessibilityMenuBarInventory(),
         visibility: NativeVisibilityProviding = NativeVisibilityBridge(),
         clock: MenuBarClockProviding = SystemMenuBarClock(),
         captureActivity: CaptureActivityMonitoring = NoCaptureActivity(),
         ownBundleIdentifier: String? = Bundle.main.bundleIdentifier,
         itemFrame: @escaping (NSStatusItem) -> CGRect? = { $0.button?.window?.frame },
         displays: @escaping () -> [MenuBarDisplay] = MenuBarDisplay.current,
         runningBundleIdentifiers: @escaping () -> Set<String> = { [] },
         isLTR: @escaping () -> Bool = { Constant.isUsingLTRLanguage },
         runsFromApplicationsFolder: @escaping () -> Bool = { true },
         pausesHidingForUnkeepableItems: @escaping () -> Bool = { false },
         defersAuthorizationPrompt: @escaping () -> Bool = { false },
         expandsWhenCaptureStarts: @escaping () -> Bool = { true },
         sensitiveApps: @escaping () -> Set<String> = { [] },
         terminationNotifications: NotificationCenter = .default,
         sectionMemory: MenuBarSectionMemory = InMemorySectionMemory(),
         workspaceNotifications: NotificationCenter? = nil,
         pinnedSections: MenuBarSectionMemory = InMemorySectionMemory(),
         placedSections: MenuBarPlacedMemory = InMemoryPlacedSections(),
         systemSections: MenuBarSystemSectionMemory = InMemorySystemSections(),
         pinsSections: @escaping () -> Bool = { false },
         ignoredDrags: @escaping () -> Set<String> = { [] },
         agentLaunches: NotificationCenter? = nil,
         trailingPositions: @escaping () -> MenuBarTrailingPositions? = { nil },
         rearrange: MenuBarRearrangeWatching = NoRearrangeWatching()) {
        self.items = items
        self.ignoredDrags = ignoredDrags
        self.trailingPositions = trailingPositions
        self.rearrange = rearrange
        self.agentLaunches = agentLaunches
        self.pinnedSections = pinnedSections
        self.placedSections = placedSections
        self.systemSections = systemSections
        self.pinsSections = pinsSections
        self.pausesHidingForUnkeepableItems = pausesHidingForUnkeepableItems
        pauseWasOn = pausesHidingForUnkeepableItems()
        self.defersAuthorizationPrompt = defersAuthorizationPrompt
        self.inventory = inventory
        self.visibility = visibility
        self.clock = clock
        self.captureActivity = captureActivity
        isCaptureActive = captureActivity.isActive
        self.expandsWhenCaptureStarts = expandsWhenCaptureStarts
        self.sensitiveApps = sensitiveApps
        self.ownBundleIdentifier = ownBundleIdentifier
        self.itemFrame = itemFrame
        self.displays = displays
        self.runningBundleIdentifiers = runningBundleIdentifiers
        self.isLTR = isLTR
        self.runsFromApplicationsFolder = runsFromApplicationsFolder
        self.sectionMemory = sectionMemory
        self.workspaceNotifications = workspaceNotifications
        observeLaunches()
        captureActivity.onChange = { [weak self] in
            self?.captureActivityDidChange()
        }
        rearrange.onRearrange = { [weak self] in
            self?.menuBarRearranged()
        }
        // Quit lifts the restriction explicitly as well as by process exit.
        terminationObserver = (terminationNotifications, terminationNotifications.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [weak self] _ in
                self?.releaseAssertion()
            })
    }

    deinit {
        heldLayoutRefreshWork?.cancel()
        terminationObserver.map { $0.0.removeObserver($0.1) }
        workspaceObservers.forEach { center, observer in center.removeObserver(observer) }
    }

    func hideBeforeArrowExists(completion: @escaping (Bool) -> Void) {
        // No status item yet, so nothing here may ask for the arrow's frame.
        guard visibility.isAvailable, runsFromApplicationsFolder(), inventory.isAuthorized else {
            completion(false)
            return
        }
        guard !holdsPresentationList, pinsSections(), !pinnedSections.sections.isEmpty,
              let wanted = hold(whenBar: .collapsed, layout: nil) else {
            completion(false)
            return
        }
        NSLog("NativeVisibility: hiding from saved sections before the arrow exists")
        // Icons are about to leave the bar, so the next position read would
        // record the wrong side of the arrow. Keep the saved sections.
        keepSavedSections = true
        state = .calibrating
        var answered = false
        let finish: (CollapseResult) -> Void = { result in
            guard !answered else { return }
            answered = true
            completion(result == .collapsed || result == .collapsedNothingHidden)
        }
        startCollapseTimeout(finish)
        activateCollapsedHold(wanted, layout: nil, completion: finish)
    }

    func collapse(completion report: @escaping (CollapseResult) -> Void) {
        NSLog("NativeVisibility: collapse() (was \(state), presentation \(holdsPresentationList ? "on" : "off"))")
        alwaysHiddenSeparatorRevealedThisExpansion = false
        tuckAlwaysHiddenOnNextExpandedHold = false
        let collapseInterval = MenuBarPerformanceSignpost.beginCollapse()
        // Presentation mode shows "could not hide" when a collapse that should
        // have hidden everything did not.
        let completion: (CollapseResult) -> Void = { [weak self] result in
            MenuBarPerformanceSignpost.endCollapse(collapseInterval)
            self?.collapseFinished(result)
            report(result)
        }
        // A permanent refusal answers at once: no layout read, no second request.
        if isHidingBlockedByOS {
            return completion(.refused(.macOSBlocksHiding))
        }
        switch state {
        case .collapsed:
            MenuBarPerformanceSignpost.endCollapse(collapseInterval)
            return report(.collapsed)
        case .calibrating:
            // The activation in flight answers the request that started it.
            MenuBarPerformanceSignpost.endCollapse(collapseInterval)
            return
        case .expanded, .unavailable:
            break
        }
        // A collapse during the camera or microphone pause is the user choosing to
        // hide again (as on the main bar, where a collapse during capture hides as
        // usual): presentation mode resumes and the collapse holds the strict list.
        if presentation.isOn, currentPhase() == .paused {
            NSLog("NativeVisibility: a collapse while presentation mode is paused; hiding again")
            resumePresentationHiding(collapsing: false)
        }
        if !hidesAlwaysHiddenSection {
            setSeparatorsVisible(true)
        }

        guard visibility.isAvailable else {
            logUnavailableOnce("NativeVisibility: hiding unavailable: the native menu-bar visibility API is not available in this build or on this macOS")
            state = .unavailable
            return completion(.unavailable)
        }
        guard runsFromApplicationsFolder() else {
            logUnavailableOnce("NativeVisibility: hiding unavailable: Hidden Bar runs from outside an Applications folder, so macOS 27 would also hide its arrow",
                               detail: "macOS 27 would also hide Hidden Bar's own arrow: it hides only apps it knows by bundle id, and Hidden Bar runs from outside an Applications folder (\((Bundle.main.bundlePath as NSString).abbreviatingWithTildeInPath))")
            state = .unavailable
            return completion(.refused(.outsideApplications))
        }
        guard inventory.isAuthorized else {
            // The strict presentation list names no app from a read, so it holds
            // without Accessibility.
            if holdsPresentationList {
                return holdPresentationListUnread(completion)
            }
            // Without Accessibility the sections cannot be read, and guessing would
            // hide icons the user kept visible. Not latched: it works as soon as
            // the permission is granted. Skipped while an alert is up, so the
            // next collapse asks instead.
            if !defersAuthorizationPrompt() {
                inventory.requestAuthorization()
            }
            logUnavailableOnce("NativeVisibility: hiding unavailable: Accessibility permission is needed to read the menu-bar sections")
            return completion(.refused(.accessibilityNeeded))
        }
        // The arrow is often still a left-edge ghost. Settings already name each
        // section, so hide from them now. A later realign reads the arrow.
        if !self.holdsPresentationList, !self.isArrangementKnown, self.pinsSections(),
           !self.pinnedSections.sections.isEmpty,
           let agentLayout = self.layoutFromPinsAndAgent(),
           let wanted = self.hold(whenBar: .collapsed, layout: agentLayout) {
            NSLog("NativeVisibility: hiding from pins and MenuBarAgent before the arrow is placed")
            keepSavedSections = true
            state = .calibrating
            startCollapseTimeout(completion)
            return activateCollapsedHold(wanted, layout: agentLayout, completion: completion)
        }
        if let layout = trustedCachedLayout() {
            if !holdsPresentationList, pausesHidingForUnkeepableItems(),
               let blocker = layout.keepWholeBlocker(unkeepableSystemItems: unkeepableSystemItems) {
                logUnavailableOnce("NativeVisibility: hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole", detail: blocker.reason)
                state = .expanded
                return completion(.refused(.unkeepableIcons(names: blocker.names)))
            }
            guard let wanted = hold(whenBar: .collapsed, layout: layout) else {
                state = .expanded
                return completion(.unavailable)
            }
            NSLog("NativeVisibility: hiding from pins and MenuBarAgent without a fresh Accessibility read")
            state = .calibrating
            startCollapseTimeout(completion)
            return activateCollapsedHold(wanted, layout: layout, completion: completion)
        }
        state = .calibrating
        startCollapseTimeout(completion)
        withLayout { [weak self] layout in
            guard let self = self else { return }
            guard let layout = layout else {
                // The strict presentation list needs no layout.
                if self.holdsPresentationList {
                    return self.holdPresentationListUnread(completion)
                }
                // The arrow is not placed. Settings still names each app's section.
                // An empty table is not an answer: holding it would hide every icon.
                if self.pinsSections(), !self.pinnedSections.sections.isEmpty,
                   let wanted = self.hold(whenBar: .collapsed, layout: nil) {
                    return self.activateCollapsedHold(wanted, layout: nil, completion: completion)
                }
                self.logUnavailableOnce("NativeVisibility: hiding unavailable: the arrow's position cannot be read yet")
                self.state = .expanded
                return completion(.unavailable)
            }
            if let blocker = self.pauseBlocker(in: layout) {
                self.logUnavailableOnce("NativeVisibility: hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole", detail: blocker.reason)
                // An expanded bar can hold a restriction for the always-hidden
                // section; left held, macOS would go on hiding the blocker.
                self.revealAll()
                self.state = .expanded
                return completion(.refused(.unkeepableIcons(names: blocker.names)))
            }
            guard let wanted = self.hold(whenBar: .collapsed, layout: layout) else {
                self.state = .expanded
                return completion(.unavailable)
            }
            self.activateCollapsedHold(wanted, layout: layout, completion: completion)
        }
    }

    private func activateCollapsedHold(_ wanted: NativeHold, layout: MenuBarLayout?,
                                       completion: @escaping (CollapseResult) -> Void) {
        activate(wanted) { [weak self] succeeded in
            guard let self = self else { return }
            guard succeeded else {
                // A refusal for good already latched the engine unavailable; the
                // controller hears the dedicated reason, not a second state.
                if self.isHidingBlockedByOS {
                    return completion(.refused(.macOSBlocksHiding))
                }
                self.state = .expanded
                completion(.unavailable)
                self.drainQueuedActivation()
                return
            }
            let unproven = layout?.unprovenVisibleSystemItems ?? []
            self.checkStillShown(self.holdsPresentationList ? [] : unproven) { [weak self] shown, hiddenByMacOS in
                guard let self = self else { return }
                self.state = shown ? .collapsed : .expanded
                if shown {
                    self.setSeparatorsVisible(false)
                }
                // The strict presentation list hides every app whatever the sections say.
                let hidesNothing = !self.holdsPresentationList && (layout?.hasNothingToHide ?? false)
                if shown {
                    completion(hidesNothing ? .collapsedNothingHidden : .collapsed)
                } else if hiddenByMacOS.isEmpty {
                    completion(.unavailable)
                } else {
                    completion(.refused(.unkeepableIcons(names: hiddenByMacOS.map(Self.displayName(ofSystemItem:)))))
                }
                self.drainQueuedActivation()
                if shown {
                    self.settleHold()
                    self.noteAgentDerivedLayout(layout)
                }
                self.flushOwedLayoutRefresh()
            }
        }
    }

    private func noteAgentDerivedLayout(_ used: MenuBarLayout?) {
        guard used != nil, didAcceptPlausibleLayout else { return }
        agentStatusBundlesAtLastRead = Set(
            MenuBarPositionSync.statusBundles(in: trailingPositions()?.values ?? [:]))
    }

    func expand() {
        // Nothing is hidden and nothing can be: stay unavailable, ask macOS nothing.
        if isHidingBlockedByOS { return revealAll() }
        NSLog("NativeVisibility: expand() (was \(state), forceHidden \(showsForceHidden))")
        // Plain expand shows the hidden section; a tuck flag left after
        // collapse-time separator prefs must not shrink the next hold (#224).
        tuckAlwaysHiddenOnNextExpandedHold = false
        // The deepest reveal lasts one expanded period: collapsing and expanding
        // again puts the force-hidden icons away as usual.
        showsForceHidden = false
        state = .expanded
        applyExpandedPresentation()
    }

    var isForceHiddenRevealed: Bool { return showsForceHidden }

    // Becoming the active app gives macOS the bar again, and the restriction it
    // holds stops naming any app but this one: every other icon leaves the bar.
    // Handing the same list back is what puts the sections where they were, so
    // the controller's Shift-click changes the menus on the left and nothing else.
    func refreshHeldLayout() {
        heldLayoutRefreshWork?.cancel()
        heldLayoutRefreshWork = nil
        if case .calibrating = state {
            owedLayoutRefresh = true
            return
        }
        if inFlightHold != nil {
            owedLayoutRefresh = true
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.heldLayoutRefreshWork = nil
            self?.performHeldLayoutRefresh()
        }
        heldLayoutRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func performHeldLayoutRefresh() {
        guard visibility.isAvailable, runsFromApplicationsFolder() else { return }
        switch state {
        case .calibrating, .unavailable:
            owedLayoutRefresh = true
            return
        case .collapsed, .expanded:
            break
        }
        if inFlightHold != nil {
            owedLayoutRefresh = true
            return
        }
        guard assertion != nil else { return }
        if let fresh = layoutFromPinsAndAgent() {
            layout = fresh
        } else if let cached = trustedCachedLayout() {
            layout = cached
        }
        guard let wanted = hold(whenBar: state, layout: layout) else { return }
        owedLayoutRefresh = false
        // A plist tick often rebuilds the same allow list. Sending it again
        // makes macOS reflow the bar for no change in who is hidden.
        if assertion != nil,
           assertionBundles == wanted.bundles,
           assertionSystemItems == wanted.systemItems {
            if state == .expanded {
                applyExpandedSeparatorVisibility(holdSucceeded: true)
            }
            return
        }
        if state == .expanded {
            activate(wanted, keepingHeldOnFailure: true) { [weak self] succeeded in
                self?.applyExpandedSeparatorVisibility(holdSucceeded: succeeded)
            }
        } else {
            activate(wanted, keepingHeldOnFailure: true) { _ in }
        }
    }

    private func flushOwedLayoutRefresh() {
        guard owedLayoutRefresh else { return }
        heldLayoutRefreshWork?.cancel()
        heldLayoutRefreshWork = nil
        performHeldLayoutRefresh()
    }

    func reapplyHeldPresentation() {
        // macOS matches the list only for an app in an Applications folder, and
        // nothing is held when hiding is unavailable: neither case may turn into
        // the one path that installs a restriction anyway.
        guard visibility.isAvailable, runsFromApplicationsFolder() else {
            NSLog("NativeVisibility: not handing the list back (available \(visibility.isAvailable), inApplications \(runsFromApplicationsFolder()))")
            return
        }
        switch state {
        case .expanded:
            // The list is rebuilt from the reading the sections were arranged
            // from, exactly like the collapse below: a fresh read here would
            // measure a bar macOS has just stripped down to the arrow, and every
            // icon it no longer lists would be placed in the wrong section.
            guard let wanted = hold(whenBar: .expanded, layout: layout) else {
                NSLog("NativeVisibility: no expanded list to hand back (cached reading \(layout == nil ? "missing" : "present"))")
                return revealAll()
            }
            NSLog("NativeVisibility: handing the expanded list back after activation (\(wanted.bundles.count) apps)")
            activate(wanted) { [weak self] succeeded in
                self?.applyExpandedSeparatorVisibility(holdSucceeded: succeeded)
            }
        case .collapsed:
            // The collapse list is computed from the same reading, so this only
            // replaces the assertion instead of deciding anything new.
            guard let wanted = hold(whenBar: .collapsed, layout: layout) else { return }
            NSLog("NativeVisibility: handing the collapse list back after activation (\(wanted.bundles.count) apps)")
            activate(wanted, keepingHeldOnFailure: true) { _ in }
        case .calibrating, .unavailable:
            break
        }
    }

    func setForceHiddenRevealed(_ revealed: Bool) {
        guard showsForceHidden != revealed else { return }
        showsForceHidden = revealed
        switch state {
        case .expanded:
            applyExpandedPresentation()
        case .collapsed, .calibrating, .unavailable:
            // Nothing is held: the flag rides along to the next expanded hold,
            // where `expand()` clears it first unless asked again.
            break
        }
    }

    func updateAlwaysHiddenSection(enabled: Bool, separatorHidden: Bool, refreshExpanded: Bool = true) {
        NSLog("NativeVisibility: always-hidden asked (enabled \(enabled), separatorHidden \(separatorHidden), refreshExpanded \(refreshExpanded), state \(state))")
        let changed = alwaysHiddenEnabled != enabled || alwaysHiddenSeparatorHidden != separatorHidden
        let tuckingAfterReveal = separatorHidden && changed && alwaysHiddenSeparatorRevealedThisExpansion
        alwaysHiddenEnabled = enabled
        alwaysHiddenSeparatorHidden = separatorHidden
        // Force-hidden icons sit beyond the always-hidden section: tucking that
        // section ends their reveal as well.
        if separatorHidden {
            showsForceHidden = false
            // A tuck without refreshing the expanded hold (collapse preflight)
            // must not stick: the next arrow expand should show hidden icons.
            if tuckingAfterReveal, refreshExpanded {
                tuckAlwaysHiddenOnNextExpandedHold = true
            }
        } else if changed {
            alwaysHiddenSeparatorRevealedThisExpansion = true
        }
        if !enabled { lastAlwaysHiddenSeparatorFrame = nil }
        switch state {
        case .collapsed:
            // A separator created while collapsed arrives visible.
            setSeparatorsVisible(false)
        case .expanded:
            // Unchanged prefs (launch tuck already applied) must not re-expand
            // and read a left-edge arrow ghost before collapseAtLaunch runs.
            guard changed else { return }
            // Show the control before the icons it anchors. A tuck waits for the
            // hold below: that hold is what takes the other icons away, and its
            // completion removes the control. Skipping the hold (a collapse is
            // about to run) leaves the control up until that collapse lands.
            if !separatorHidden {
                setSeparatorsVisible(true)
            }
            if refreshExpanded {
                if tuckAlwaysHiddenOnNextExpandedHold,
                   let wanted = holdAfterOptionClickTuck() {
                    activate(wanted) { [weak self] succeeded in
                        guard let self else { return }
                        self.applyExpandedSeparatorVisibility(holdSucceeded: succeeded)
                    }
                } else {
                    applyExpandedPresentation()
                }
                tuckAlwaysHiddenOnNextExpandedHold = false
                if separatorHidden {
                    alwaysHiddenSeparatorRevealedThisExpansion = false
                }
            }
        case .calibrating, .unavailable:
            setSeparatorsVisible(true)
        }
    }

    // With pinned sections an app can be always hidden without the separator
    // (Preferences sets it), so a pinned always-hidden app counts too.
    private var hidesAlwaysHiddenSection: Bool {
        let hasSection = alwaysHiddenEnabled
            || (pinsSections() && pinnedSections.sections.values.contains(.alwaysHidden))
            || systemSections.sections.values.contains(.alwaysHidden)
        return hasSection && alwaysHiddenSeparatorHidden
    }

    // Force-hide must keep a restriction even on a full expand, or those icons return.
    private var hasForcedHidden: Bool {
        (pinsSections() && pinnedSections.sections.values.contains(.forcedHidden))
            || systemSections.sections.values.contains(.forcedHidden)
    }

    private func systemAllowList(for bar: MenuBarEngineState) -> [Int] {
        SystemItemAllowList.allowed(overrides: systemSections.allowListOverrides, bar: sectionBarState(for: bar))
    }

    // Option-click put the always-hidden control back: only the visible section
    // stays on the bar until the next collapse.
    private func holdAfterOptionClickTuck() -> NativeHold? {
        guard state == .expanded else { return nil }
        let groups = sectionMap(layout: layout)
        let bundles = MenuBarSectionGroups.allowedBundles(sections: groups, bar: .collapsed)
        return NativeHold(systemItems: systemAllowList(for: .expanded), bundles: bundles)
    }

    private func sectionBarState(for bar: MenuBarEngineState) -> MenuBarSectionBarState {
        switch bar {
        case .collapsed, .calibrating, .unavailable:
            return .collapsed
        case .expanded:
            // Force-hidden icons only come back for the deepest reveal, and the
            // always-hidden section is the one they sit beyond.
            if showsForceHidden { return .everything }
            if tuckAlwaysHiddenOnNextExpandedHold, hidesAlwaysHiddenSection, pinsSections() {
                return .collapsed
            }
            return .expanded(showAlwaysHidden: !hidesAlwaysHiddenSection)
        }
    }

    /// Candidate apps for the allow-list: pinned + remembered + catalog + layout +
    /// launched-since-read. Force-hide must not depend on a fresh arrow read
    /// (FancyTool `bundleUniverse`).
    ///
    /// Do **not** dump every `NSWorkspace` process into the allow-list: ~100
    /// unrelated ids (Dock, Finder, WebKit, …) makes MenuBarClientCore blank the
    /// bar (probed kids 1 and 2). Only running apps already in that candidate set.
    private func bundleUniverse(layout: MenuBarLayout?) -> Set<String> {
        // The stored table names the allow-list only while pins are on; with
        // them off the reads own the sections, as `fillRunningAppsTheReadMissed`.
        var universe = Set(sectionMemory.sections.keys)
        if pinsSections() {
            universe.formUnion(pinnedSections.sections.keys)
        }
        universe.formUnion(launchedSinceRead)
        if let layout {
            universe.formUnion(layout.sections.keys)
        }
        // An app that was already running when Hidden Bar started never posts a
        // launch. Its menu-bar position is the record that it has an icon.
        if let positions = trailingPositions()?.values {
            universe.formUnion(MenuBarPositionSync.statusBundles(in: positions)
                .intersection(runningBundleIdentifiers()))
        }
        // String key: HiddenBarTests compiles this file without UserDefaults.Key.
        if let seen = AppDefaults.store.dictionary(forKey: "menuBarCatalogFirstSeen") {
            universe.formUnion(seen.keys)
        }
        universe.formUnion(runningBundleIdentifiers().intersection(universe))
        if let own = ownBundleIdentifier {
            universe.remove(own)
        }
        universe.subtract(MenuBarLayoutResolver.systemItemOwners)
        return universe
    }

    /// The bundle of the inventory item whose Accessibility frame centre is
    /// nearest `x`, within `tolerance`. MenuBarAgent keys that lost their
    /// owner name their bundle this way; a miss means nothing draws there (an
    /// agent ghost), and the key stays unregioned.
    func inventoryBundle(nearAXCenter x: CGFloat, tolerance: CGFloat) -> String? {
        let drawn = lastInventorySnapshot.filter { $0.bundleIdentifier != nil }
        guard let hit = drawn.min(by: { abs($0.frame.midX - x) < abs($1.frame.midX - x) }),
              abs(hit.frame.midX - x) <= tolerance else { return nil }
        return hit.bundleIdentifier
    }

    /// Section per bundle in the universe. Pinned wins when beta is on; else layout,
    /// then last remembered; unknown defaults to visible so expand+force-hide never
    /// activates with an empty app list.
    private func sectionMap(layout: MenuBarLayout?) -> [String: MenuBarSection] {
        var map: [String: MenuBarSection] = [:]
        for bundle in bundleUniverse(layout: layout) {
            if pinsSections(), let pinned = pinnedSections.sections[bundle] {
                map[bundle] = pinned
            } else if let fromLayout = layout?.sections[bundle] {
                map[bundle] = fromLayout
            } else if let remembered = sectionMemory.sections[bundle] {
                map[bundle] = remembered
            } else {
                map[bundle] = .visible
            }
        }
        return map
    }

    // Pinned sections hide the always-hidden section again at every collapse,
    // so an expand never shows it unless Option-click revealed it since (#224).
    func separatorsHiddenForCollapse(current: Bool) -> Bool {
        return pinsSections() ? true : current
    }

    // Where macOS 27 knows an app by its bundle id: /Applications (and folders
    // in it, such as Setapp's). Not ~/Applications: run from there, the arrow
    // still disappears on collapse. Symlinks are resolved first.
    static func isInApplicationsFolder(_ bundleURL: URL,
                                       applicationFolders: [URL] = FileManager.default.urls(for: .applicationDirectory,
                                                                                            in: .localDomainMask)) -> Bool {
        let path = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        return applicationFolders.contains { folder in
            path.hasPrefix(folder.resolvingSymlinksInPath().standardizedFileURL.path + "/")
        }
    }

    // Sections are per app and come from the arrangement, which a display change
    // does not alter, so a held restriction stays right and the bar stays
    // collapsed. Only an unused cache is dropped; the next read from an
    // unrestricted bar measures against the displays connected then.
    func invalidateLayout() {
        let fingerprint = MenuBarDisplay.connectionFingerprint()
        if fingerprint != inventoryValidForDisplayFingerprint {
            generation += 1
            lastInventorySnapshot = []
            inventoryValidForDisplayFingerprint = ""
        }
        if assertion == nil {
            layout = nil
        }
        lastSystemVisibilityCheckUptime = -1_000
        lastSystemVisibilityCheckItems = []
    }

    // Expanded shows the hidden section. Always-hidden icons stay out unless
    // Option-click cleared `alwaysHiddenSeparatorHidden` (#224). Force-hide and
    // presentation always keep a hold: never `revealAll` while those apply.
    //
    // While presenting, the expanded bar keeps a restriction too: the hidden
    // section shows except the sensitive apps. A missing layout never falls back
    // to revealing then; the strict list needs none.
    private func applyExpandedPresentation() {
        if isHidingBlockedByOS { return revealAll() }
        let presenting = holdsPresentationList
        let mustHold = hidesAlwaysHiddenSection || presenting || hasForcedHidden || hasAlwaysHiddenContent
        guard mustHold, visibility.isAvailable, runsFromApplicationsFolder() else {
            NSLog("NativeVisibility: expanded presentation has nothing to hold (mustHold \(mustHold), available \(visibility.isAvailable), inApplications \(runsFromApplicationsFolder()))")
            return revealAll()
        }
        // The control is on the bar before the allow-list brings the other icons.
        if !hidesAlwaysHiddenSection {
            setSeparatorsVisible(true)
        }
        guard inventory.isAuthorized else {
            guard presenting, let wanted = hold(whenBar: .expanded, layout: nil) else {
                NSLog("NativeVisibility: expanded presentation needs Accessibility")
                return revealAll()
            }
            return activate(wanted) { [weak self] succeeded in
                self?.applyExpandedSeparatorVisibility(holdSucceeded: succeeded)
            }
        }
        if let cached = trustedCachedLayout() {
            NSLog("NativeVisibility: expanded presentation from cached sections without a fresh Accessibility read")
            guard let wanted = hold(whenBar: .expanded, layout: cached) else {
                NSLog("NativeVisibility: expanded presentation computed no hold (state \(state))")
                return revealAll()
            }
            return activate(wanted) { [weak self] succeeded in
                guard let self else { return }
                self.applyExpandedSeparatorVisibility(holdSucceeded: succeeded)
                if succeeded {
                    self.settleHold()
                }
            }
        }
        withLayout { [weak self] layout in
            guard let self = self else { return }
            if layout == nil, !self.didAcceptPlausibleLayout,
               !(self.pinsSections() && !self.pinnedSections.sections.isEmpty) {
                NSLog("NativeVisibility: expanded presentation has no plausible layout yet")
                return
            }
            if let blocker = self.pauseBlocker(in: layout) {
                self.logUnavailableOnce("NativeVisibility: hiding unavailable: an icon right of the arrow cannot be kept visible, so the bar stays whole", detail: blocker.reason)
                return self.revealAll()
            }
            guard let wanted = self.hold(whenBar: .expanded, layout: layout) else {
                NSLog("NativeVisibility: expanded presentation computed no hold (state \(self.state))")
                return self.revealAll()
            }
            self.activate(wanted) { [weak self] succeeded in
                guard let self else { return }
                self.applyExpandedSeparatorVisibility(holdSucceeded: succeeded)
                if succeeded {
                    self.settleHold()
                }
            }
        }
    }

    /// Pins / separator feature / system table still name an always-hidden zone.
    private var hasAlwaysHiddenContent: Bool {
        alwaysHiddenEnabled
            || (pinsSections() && pinnedSections.sections.values.contains(.alwaysHidden))
            || systemSections.sections.values.contains(.alwaysHidden)
    }

    /// After an expanded hold: keep the always-hidden control visible when
    /// Option-click asked to show separators (`!hidesAlwaysHiddenSection`).
    /// Force-hide must not glue that control shut: only a failed hold reveals
    /// everything including the separator.
    private func applyExpandedSeparatorVisibility(holdSucceeded: Bool) {
        setSeparatorsVisible(holdSucceeded ? !hidesAlwaysHiddenSection : true)
    }

    private func revealAll() {
        NSLog("NativeVisibility: releasing the hold, so the whole bar shows (state \(state))")
        releaseAssertion()
        setSeparatorsVisible(true)
    }

    /// Shows every section including always-hidden, but keeps force-hidden out.
    private func revealMaximally() {
        guard hasForcedHidden else { return revealAll() }
        let hold = NativeHold(
            systemItems: SystemItemAllowList.allowed(
                overrides: systemSections.allowListOverrides,
                bar: .expanded(showAlwaysHidden: true)),
            bundles: MenuBarSectionGroups.allowedBundles(
                sections: sectionMap(layout: layout),
                bar: .expanded(showAlwaysHidden: true)))
        activate(hold, keepingHeldOnFailure: true) { [weak self] succeeded in
            self?.setSeparatorsVisible(succeeded)
        }
    }

    func realignCollapsedBarToArrow() -> Bool {
        if state == .expanded || state == .unavailable { return true }
        guard state == .collapsed, assertion != nil else { return false }
        guard let arrow = items?.toggleItem else { return false }
        if !arrow.isVisible {
            NSLog("NativeVisibility: the arrow is not visible after hiding; showing the bar")
            revealAll()
            state = .expanded
            if let expandBar { expandBar() } else { expand() }
            return true
        }
        return isArrangementKnown
    }

    private func pauseBlocker(in layout: MenuBarLayout?) -> (reason: String, names: [String])? {
        guard !holdsPresentationList, pausesHidingForUnkeepableItems(), let layout = layout else { return nil }
        return layout.keepWholeBlocker(unkeepableSystemItems: unkeepableSystemItems)
    }

    func pauseHidingDidChange() {
        let pauses = pausesHidingForUnkeepableItems()
        guard pauses != pauseWasOn else { return }
        pauseWasOn = pauses
        guard state == .expanded else { return }
        applyExpandedPresentation()
    }

    // The sections as the user arranged them. Read fresh only from an
    // unrestricted bar; while a restriction is active the cached ones stand in.
    // `ignoringHold` is the one follow-up after the arrow appears: it reads
    // again, but does not rewrite saved sections from stale hidden positions.
    // Superseded by any later expand or activation, like an activation is.
    private func withLayout(ignoringHold: Bool = false, _ body: @escaping (MenuBarLayout?) -> Void) {
        // While a hold is active, the cached layout still stands in. A collapse
        // with pinned sections is the exception: Settings may have named zones
        // the bar must reconcile before hiding again.
        if assertion != nil, !ignoringHold,
           state != .calibrating || (!pinsSections() && alwaysHiddenEnabled) {
            return body(layout)
        }
        guard let arrow = items?.toggleItem,
              var boundary = itemFrame(arrow) else { return body(nil) }
        var alwaysHiddenFrame = alwaysHiddenEnabled ? items?.alwaysHiddenItem.flatMap(itemFrame) : nil
        if let frame = alwaysHiddenFrame, frame.width > 1, frame.height > 1 {
            lastAlwaysHiddenSeparatorFrame = frame
        } else if alwaysHiddenEnabled {
            // Tucked or zero-length: keep zoning with the last real boundary.
            alwaysHiddenFrame = lastAlwaysHiddenSeparatorFrame
        }
        #if DEBUG
        if let x = Self.debugBoundaryX {
            boundary.origin.x = x - boundary.width / 2
        }
        if alwaysHiddenEnabled, let x = Self.debugAlwaysHiddenX {
            alwaysHiddenFrame = CGRect(x: x, y: boundary.minY, width: 1, height: boundary.height)
            lastAlwaysHiddenSeparatorFrame = alwaysHiddenFrame
        }
        #endif
        // Measured from an arrow macOS has not placed, every icon is right of it:
        // nothing would hide, and the read would be cached and remembered.
        guard Self.isPlaced(arrow: boundary, displays: displays()) else {
            NSLog("NativeVisibility: the arrow at \(NSStringFromRect(boundary)) is not placed in the menu bar yet; sections not read")
            return body(nil)
        }
        let isLTR = self.isLTR()
        // The always-hidden boundary comes from the separator's frame, which AppKit
        // can report wrongly while the item is out of the bar or just put back.
        // Read from such a frame, every always-hidden app would count as hidden,
        // and with pinned sections as dragged there.
        var alwaysHiddenBoundaryKnown = true
        var separatorNote = ""
        // No item means the section was turned off (its frame is nil by design); the
        // controller removes the item without telling the engine until the next update.
        if alwaysHiddenEnabled, items?.alwaysHiddenItem != nil {
            let separatorItem = items?.alwaysHiddenItem
            let inBar = separatorItem != nil && !alwaysHiddenSeparatorTakenOut
            let distrust = Self.alwaysHiddenSeparatorDistrust(frame: alwaysHiddenFrame, isInBar: inBar, arrow: boundary,
                                                              displays: displays(), isLTR: isLTR)
            // On every read, so a report shows the frame a wrong read came from
            // even when it passed the check.
            let verdict = distrust.map { "NOT trusted: " + $0 } ?? "trusted"
            let frameText = alwaysHiddenFrame.map { NSStringFromRect($0) } ?? "none"
            let visibleText = separatorItem.map { String($0.isVisible) } ?? "none"
            let lengthText = separatorItem.map { String(describing: $0.length) } ?? "none"
            separatorNote = "always-hidden separator \(verdict) at \(frameText), item visible \(visibleText) length \(lengthText), taken out \(alwaysHiddenSeparatorTakenOut), arrow \(NSStringFromRect(boundary))"
            if distrust != nil {
                alwaysHiddenFrame = nil
                alwaysHiddenBoundaryKnown = false
            }
        }
        if !ignoringHold, let cached = trustedCachedLayout() {
            NSLog("NativeVisibility: layout from cached sections without a fresh Accessibility read")
            layout = cached
            return body(cached)
        }
        generation += 1
        let generation = self.generation
        let agentBundles = Set(MenuBarPositionSync.statusBundles(in: trailingPositions()?.values ?? [:]))
        let readScope = layoutInventoryReadScope(agentBundles: agentBundles)
        let layoutReadInterval = MenuBarPerformanceSignpost.beginLayoutRead(readScope.signpostLabel)
        let applyInventory: ([MenuBarInventoryItem]) -> Void = { [weak self] inventory in
            defer { MenuBarPerformanceSignpost.endLayoutRead(layoutReadInterval) }
            guard let self = self, generation == self.generation else { return }
            // Read after the snapshot, which takes about a second: a display
            // attached meanwhile is then known. An arrow on no display has no
            // edge to measure the sections from.
            let displays = self.displays()
            guard !displays.isEmpty else {
                NSLog("NativeVisibility: no displays yet; skipping layout read at x=\(boundary.midX)")
                return body(nil)
            }
            guard MenuBarDisplay.containing(appKitFrame: boundary, in: displays) != nil else {
                NSLog("NativeVisibility: the arrow at \(NSStringFromRect(boundary)) is on no display \(displays.map { NSStringFromRect($0.appKitFrame) })")
                return body(nil)
            }
            let menuBarHidden = self.inventory.menuBarWasHiddenAtLastSnapshot
            if menuBarHidden, let previous = self.layout ?? self.lastCompleteLayout {
                var kept = previous
                if self.pinsSections() {
                    let table = self.pinnedSections.sections
                    for bundle in kept.sections.keys {
                        if let pinned = table[bundle] { kept.sections[bundle] = pinned }
                    }
                }
                let filled = self.fillRunningAppsTheReadMissed(&kept)
                NSLog("NativeVisibility: the menu bar is hidden, so the read lists no app; keeping the last read (hidden \(kept.bundles(in: [.hidden])), always hidden \(kept.bundles(in: [.alwaysHidden])), filled in \(filled))")
                self.layout = kept
                return body(kept)
            }
            guard Self.isPlausibleArrowFrame(boundary, displays: displays, isLTR: isLTR) else {
                NSLog("NativeVisibility: ignoring unsettled arrow at x=\(boundary.midX) (screens \(displays.map { "mid=\($0.appKitFrame.midX)" }))")
                return body(nil)
            }
            var layoutInventory = inventory
            var layoutBoundary = boundary
            var layoutAlways = alwaysHiddenFrame
            if let positions = self.trailingPositions(),
               let own = self.ownBundleIdentifier,
               let arrowPos = positions.position(bundle: own, autosave: "hiddenbar_expandcollapse") {
                layoutInventory = positions.replacingFrames(in: inventory)
                layoutBoundary = CGRect(x: -arrowPos, y: 0, width: max(boundary.width, 1), height: max(boundary.height, 1))
                if self.alwaysHiddenEnabled,
                   let separator = positions.position(bundle: own, autosave: "hiddenbar_terminate") {
                    layoutAlways = CGRect(x: -separator, y: 0, width: 1, height: layoutBoundary.height)
                }
                nativeVisibilityVerbose("NativeVisibility: ordering from MenuBarAgent positions, arrow \(arrowPos)")
            }
            var layout = MenuBarLayoutResolver.resolve(inventory: layoutInventory,
                                                       separatorFrame: layoutBoundary,
                                                       alwaysHiddenSeparatorFrame: layoutAlways,
                                                       displays: displays,
                                                       isLTR: isLTR,
                                                       excludingBundle: self.ownBundleIdentifier)
            let trustPositions = self.assertion == nil && !self.keepSavedSections
            // While the bar is collapsed and a hold is active, a read must not
            // store positions macOS reflowed. During calibrating and expanded
            // holds, pin drags still need to reach Settings.
            let trustPinTable = !self.keepSavedSections && self.state != .collapsed
            if !alwaysHiddenBoundaryKnown {
                layout.sections = MenuBarLayoutResolver.keepingAlwaysHidden(layout.sections,
                                                                            remembered: self.sectionMemory.sections)
            }
            if layout.isIncomplete {
                if let complete = self.lastCompleteLayout {
                    layout = layout.fillingIn(from: complete)
                }
                NSLog("NativeVisibility: the active menu bar overflows or is full up to the notch; apps it does not list keep their last known section")
            } else if !menuBarHidden && trustPositions {
                self.lastCompleteLayout = layout
            }
            var tableChanged = false
            if self.pinsSections() {
                var observed = self.sectionMemory.sections
                var table = self.pinnedSections.sections
                // A frame read must not move an app between hidden and always
                // hidden. The user changes that section, or drags that app's icon.
                let tableBefore = table
                layout.sections = PinnedSectionResolver.resolve(read: layout.sections,
                                                                launchedSinceRead: self.launchedSinceRead,
                                                                ignoringDrags: self.ignoredDrags(),
                                                                placedByUser: self.placedSections.bundles,
                                                                acceptObservedMoves: self.didAcceptPlausibleLayout,
                                                                followMovedIcons: self.followMovedIconsOnNextRead,
                                                                knowsAlwaysHidden: alwaysHiddenBoundaryKnown,
                                                                observed: &observed, table: &table)
                self.followMovedIconsOnNextRead = false
                let edited = table.filter { tableBefore[$0.key] != nil && tableBefore[$0.key] != $0.value }
                if !edited.isEmpty {
                    NSLog("NativeVisibility: the read moved pinned sections: \(edited.keys.sorted().map { "\($0) \(tableBefore[$0]!) to \(table[$0]!)" })")
                }
                // Pinned to Visible, the macOS extras row decides for every extra, also one
                // macOS put left of the arrow: the pause switch keeps the bar whole for it (#610).
                if layout.sections[MenuBarLayoutResolver.systemExtrasBundle] == .visible {
                    layout.countSystemExtrasAsVisible()
                }
                if trustPositions {
                    self.sectionMemory.sections = observed
                }
                if trustPinTable {
                    self.pinnedSections.sections = table
                    tableChanged = table != tableBefore
                    for (bundle, section) in table
                        where tableBefore[bundle] != nil && tableBefore[bundle] != section {
                        NSLog("NativeVisibility: \(bundle) follows its icon to \(section) (pinned \(tableBefore[bundle]!))")
                    }
                }
            } else if trustPositions {
                self.sectionMemory.sections.merge(layout.sections) { _, read in read }
            }
            self.launchedSinceRead.subtract(layout.sections.keys)
            // What the read listed, before apps that only started are filled in:
            // those may have no menu-bar icon at all. A read from a hidden menu
            // bar lists nothing worth recording.
            if !menuBarHidden {
                self.onUnrestrictedRead?(layout, inventory)
            }
            // The table grew or moved: an open Settings › Icons lists it at once.
            // The controller skips what the engine posts, having applied it.
            if tableChanged {
                NotificationCenter.default.post(name: .pinnedSectionsChanged, object: self)
            }
            let filledIn = self.fillRunningAppsTheReadMissed(&layout)
            if !filledIn.isEmpty {
                NSLog("NativeVisibility: running apps the read did not list keep their saved section: \(filledIn)\(menuBarHidden ? " (the menu bar is hidden)" : "")")
            }
            var missing = self.launchedSinceRead
            if layout.isIncomplete {
                missing.formUnion(self.runningBundleIdentifiers())
            }
            for bundle in missing where layout.sections[bundle] == nil
                && bundle != self.ownBundleIdentifier
                && !MenuBarLayoutResolver.systemItemOwners.contains(bundle) {
                // A launch or overflow can leave an app out of the read. Its
                // saved section wins; unknown apps stay visible.
                layout.sections[bundle] = self.knownOrVisibleSection(of: bundle)
            }
            let logSuffix = separatorNote.isEmpty ? "" : "; \(separatorNote), read incomplete \(layout.isIncomplete)"
            nativeVisibilityVerbose(
                "NativeVisibility: arrow at x=\(boundary.midX); visible \(layout.bundles(in: [.visible])), hidden \(layout.bundles(in: [.hidden])), always hidden \(layout.bundles(in: [.alwaysHidden]))\(logSuffix)")
            nativeVisibilityVerbose(
                "NativeVisibility: bar order \(Self.describeBarOrder(inventory, arrow: boundary, own: self.ownBundleIdentifier))")
            if !layout.unnameableVisibleItems.isEmpty || !layout.unprovenVisibleSystemItems.isEmpty {
                nativeVisibilityVerbose(
                    "NativeVisibility: visible without a bundle id \(layout.unnameableVisibleItems); visible system extras to check \(layout.unprovenVisibleSystemItems)")
            }
            let unkeepableApps = layout.unkeepableVisibleApps
            if !unkeepableApps.isEmpty, !Set(unkeepableApps).isSubset(of: Self.knownUnkeepableApps) {
                NSLog("NativeVisibility: macOS hides \(unkeepableApps) although they are allowed: they run from outside an Applications folder")
                Self.knownUnkeepableApps = Array(Set(Self.knownUnkeepableApps).union(unkeepableApps)).sorted()
                NotificationCenter.default.post(name: .unkeepableSystemItemsChanged, object: nil)
            }
            if trustPositions {
                self.didAcceptPlausibleLayout = true
                self.layout = layout
                self.agentStatusBundlesAtLastRead = Set(
                    MenuBarPositionSync.statusBundles(in: self.trailingPositions()?.values ?? [:]))
                self.inventoryValidForDisplayFingerprint = MenuBarDisplay.connectionFingerprint()
            }
            body(layout)
            if layout.isIncomplete {
                self.scheduleOverflowReads()
            }
        }
        switch readScope {
        case .partial(let bundles):
            inventory.snapshot(onlyBundles: bundles) { [weak self] partial in
                guard let self else { return }
                var merged = self.lastInventorySnapshot.filter { item in
                    guard let bundle = item.bundleIdentifier else { return true }
                    return !bundles.contains(bundle)
                }
                merged.append(contentsOf: partial)
                self.lastInventorySnapshot = merged
                applyInventory(merged)
            }
        case .full:
            inventory.snapshot { [weak self] inventory in
                guard let self else { return }
                self.lastInventorySnapshot = inventory
                applyInventory(inventory)
            }
        }
    }

    // Reads the bar again once a restriction makes room for the icons an
    // overflowing read could not see (`overflowReadWaits`). Superseded by the
    // next overflowing read. A read that finds the restriction gone, or a swap
    // in flight, waits for the next one: with nothing held the next collapse
    // reads every app anyway. Once macOS refuses the restriction for good no
    // restriction will make room, so none is scheduled and pending ones stop.
    private func scheduleOverflowReads() {
        guard inventory.isAuthorized, !holdsPresentationList, !isHidingBlockedByOS else { return }
        overflowReadToken += 1
        attemptOverflowRead(token: overflowReadToken, attempt: 0)
    }

    private func attemptOverflowRead(token: Int, attempt: Int) {
        guard attempt < Self.overflowReadWaits.count else { return }
        scheduleLaunchRead(Self.overflowReadWaits[attempt]) { [weak self] in
            guard let self = self, token == self.overflowReadToken, !self.isHidingBlockedByOS else { return }
            guard self.assertion != nil, self.state != .calibrating, self.inFlightHold == nil,
                  self.generation == self.assertionGeneration, !self.holdsPresentationList,
                  self.inventory.isAuthorized,
                  let arrow = self.items?.toggleItem, let boundary = self.itemFrame(arrow),
                  Self.isPlaced(arrow: boundary, displays: self.displays()) else {
                return self.attemptOverflowRead(token: token, attempt: attempt + 1)
            }
            self.inventory.snapshot { [weak self] inventory in
                guard let self = self, token == self.overflowReadToken, self.assertion != nil,
                      !self.inventory.menuBarWasHiddenAtLastSnapshot else { return }
                var found: [String: [MenuBarInventoryItem]] = [:]
                for item in inventory where !item.isUnreadable {
                    guard let bundle = item.bundleIdentifier, bundle != self.ownBundleIdentifier,
                          !MenuBarLayoutResolver.systemItemOwners.contains(bundle),
                          !self.isRemembered(bundle), self.launchReads[bundle] == nil else { continue }
                    found[bundle, default: []].append(item)
                }
                if !found.isEmpty {
                    NSLog("NativeVisibility: apps an overflowing read missed showed their status items once the restriction made room: \(found.keys.sorted())")
                }
                for bundle in found.keys.sorted() {
                    self.launchRead(bundle, items: found[bundle]!, boundary: boundary)
                }
            }
        }
    }

    private enum LayoutInventoryReadScope {
        case full
        case partial(Set<String>)

        var signpostLabel: String {
            switch self {
            case .full: return "full"
            case .partial(let bundles): return "partial(\(bundles.count))"
            }
        }
    }

    /// Whether `withLayout` must walk every app or only bundles that need proof.
    private func layoutInventoryReadScope(agentBundles: Set<String>) -> LayoutInventoryReadScope {
        let known = pinsSections() ? Set(pinnedSections.sections.keys) : Set(sectionMemory.sections.keys)
        guard launchedSinceRead.subtracting(known).isEmpty else { return .full }
        guard didAcceptPlausibleLayout else { return .full }
        let newBundles = agentBundles.subtracting(agentStatusBundlesAtLastRead)
        let systemOwners = Set(MenuBarLayoutResolver.systemItemOwners)
        let needsSystemProof: Set<String> = {
            guard let prior = lastCompleteLayout, !prior.unprovenVisibleSystemItems.isEmpty else { return [] }
            return systemOwners
        }()
        guard !newBundles.isEmpty, lastCompleteLayout != nil else { return .full }
        return .partial(newBundles.union(needsSystemProof))
    }

    /// Pinned or remembered sections and the last unrestricted read are enough
    /// to hold again without walking every app through Accessibility.
    private func trustedCachedLayout() -> MenuBarLayout? {
        pinnedCachedLayout() ?? memoryCachedLayout()
    }

    /// Hold from pinned sections plus MenuBarAgent; lightweight checks reuse the
    /// last full read's unkeepable metadata instead of walking every app.
    private func pinnedCachedLayout() -> MenuBarLayout? {
        guard !holdsPresentationList else { return nil }
        guard pinsSections(), !pinnedSections.sections.isEmpty else { return nil }
        // The pause switch needs a real inventory: it keeps the bar whole when
        // macOS would hide a visible icon. With the switch off, pins already
        // name the allow list, so the walk would not change who stays shown.
        guard didAcceptPlausibleLayout || !pausesHidingForUnkeepableItems() else { return nil }
        guard var layout = layoutFromPinsAndAgent() else { return nil }
        // Any app start sets launchedSinceRead, and only a full Accessibility
        // walk used to clear it. Pins already name known apps. An app with no
        // pin yet takes the new-app section, which is hidden.
        // sectionMap defaults an app it has never seen to visible. A launch
        // that has no pin yet belongs in the new-app section, which is hidden.
        for bundle in launchedSinceRead where pinnedSections.sections[bundle] == nil {
            layout.sections[bundle] = rememberedSection(of: bundle)
        }
        return layout
    }

    private func layoutFromPinsAndAgent() -> MenuBarLayout? {
        guard let values = trailingPositions()?.values,
              values[MenuBarPositionSync.arrowKey] != nil else { return nil }
        var layout = MenuBarLayout.fromPinsAndAgent(
            positions: values,
            pins: pinnedSections.sections,
            rememberedUnkeepable: lastCompleteLayout?.appsMacOSHides ?? [:],
            prior: lastCompleteLayout)
        layout.sections = sectionMap(layout: layout)
        return layout
    }

    /// Section memory and MenuBarAgent numbers, when pins are off.
    private func memoryCachedLayout() -> MenuBarLayout? {
        guard !holdsPresentationList else { return nil }
        guard !pinsSections() else { return nil }
        guard didAcceptPlausibleLayout, launchedSinceRead.isEmpty else { return nil }
        guard let values = trailingPositions()?.values,
              values[MenuBarPositionSync.arrowKey] != nil else { return nil }
        let agentBundles = Set(MenuBarPositionSync.statusBundles(in: values))
        guard agentBundles == agentStatusBundlesAtLastRead else { return nil }
        var layout = MenuBarLayout.fromPinsAndAgent(
            positions: values,
            pins: sectionMemory.sections,
            rememberedUnkeepable: lastCompleteLayout?.appsMacOSHides ?? [:],
            prior: lastCompleteLayout)
        layout.sections = sectionMap(layout: layout)
        return layout
    }

    // Activates the new restriction before dropping the old one, so switching
    // between collapsed and expanded never flashes the whole bar visible.
    // `keepingHeldOnFailure`: a swap that only updates the list (a launch, a lift)
    // leaves the old restriction in place when macOS refuses the new one, since
    // that one still hides what the user asked to hide. Not while presenting: the
    // old list may show an app the presentation must hide, so that fails open.
    //
    // Overlapping wishes queue like FancyTool: one in-flight activation, later
    // targets replace each other and run when the current one lands, generation
    // cancel alone would drop a force-hide update that arrived mid-collapse.
    private func activate(_ hold: NativeHold, keepingHeldOnFailure: Bool = false,
                          completion: @escaping (Bool) -> Void) {
        // macOS refused the restriction for good: asking again changes nothing.
        guard !isHidingBlockedByOS else { return completion(false) }
        if inFlightHold != nil {
            let earlier = queuedCompletion
            queuedHold = hold
            queuedKeepingHeldOnFailure = keepingHeldOnFailure
            queuedCompletion = { ok in
                earlier?(ok)
                completion(ok)
            }
            return
        }
        beginActivation(hold, keepingHeldOnFailure: keepingHeldOnFailure, completion: completion)
    }

    private func beginActivation(_ hold: NativeHold, keepingHeldOnFailure: Bool,
                                 completion: @escaping (Bool) -> Void) {
        // Read once: the phase may change while the answer is on its way, and the
        // list being activated was decided from the phase as it is now.
        let presentingHold = holdsPresentationList
        // A stuck empty allow-list (legacy force-hide bug) intersects any new
        // assertion down to nothing while both are held. Drop it first. The
        // presentation list hides every app on purpose and must be kept: dropping
        // it while the mode is on would show every app for a moment.
        if assertion != nil, assertionBundles.isEmpty, !assertionHoldsPresentation,
           !hold.bundles.isEmpty {
            assertion?.invalidate()
            assertion = nil
            assertionBundles = []
            assertionSystemItems = Self.systemItemsToKeep
            assertionHoldsPresentation = false
        }

        // Before the first plausible read this session, an empty app list means a
        // lost store rather than an answer: holding it leaves only Hidden Bar (and
        // maybe a couple of system tokens), which looks like "every icon
        // disappeared". A Settings table that names apps is an answer even when
        // every one of them is hidden. After one read, nothing to keep visible
        // is a real state too, and refusing it left the arrow doing nothing.
        let settingsNameApps = pinsSections() && !pinnedSections.sections.isEmpty
        if hold.bundles.isEmpty, !presentingHold, !didAcceptPlausibleLayout, !settingsNameApps {
            AppLog.publicLine("NativeVisibility: refusing empty app allow-list; leaving the bar unrestricted")
            NSLog("NativeVisibility: refusing empty app allow-list (system \(hold.systemItems.count) tokens)")
            assertion?.invalidate()
            assertion = nil
            assertionBundles = []
            assertionSystemItems = Self.systemItemsToKeep
            assertionHoldsPresentation = false
            inFlightHold = nil
            watchClock()
            completion(false)
            drainQueuedActivation()
            return
        }

        generation += 1
        let generation = self.generation
        inFlightHold = hold
        let allowed = (ownBundleIdentifier.map { [$0] } ?? []) + hold.bundles
        logActivatedHold(hold, presenting: presentingHold)
        NSLog("NativeVisibility: activating \(hold.bundles.count) apps, \(hold.systemItems.count) system tokens")
        visibility.activate(allowedSystemItems: hold.systemItems,
                            allowedBundleIdentifiers: allowed) { [weak self] result in
            guard let self = self else { return }
            guard generation == self.generation else {
                if case .success(let stale) = result { stale.invalidate() }
                // Something newer (a read, an expand, a release) already dropped
                // this answer, so nothing is in flight any more. Leaving the
                // marker set would hold every later wish in the queue for good:
                // the collapse queued behind this one would never be asked for.
                if self.inFlightHold == hold { self.inFlightHold = nil }
                self.drainQueuedActivation()
                return
            }
            self.inFlightHold = nil
            switch result {
            case .success(let newAssertion):
                let old = self.assertion
                self.assertion = newAssertion
                self.assertionBundles = hold.bundles
                self.assertionSystemItems = hold.systemItems
                self.assertionHoldsPresentation = presentingHold
                self.assertionGeneration = generation
                if let allowed = self.temporaryAllow, !hold.bundles.contains(allowed.bundle) {
                    self.temporaryAllow = nil
                }
                old?.invalidate()
                self.watchClock()
                // Collapse still runs checkStillShown after this returns. Draining
                // the queue here would bump `generation` and abort that check,
                // leaving state stuck on .calibrating with a sparse allow-list.
                let deferDrain = self.state == .calibrating
                completion(true)
                if !deferDrain {
                    self.drainQueuedActivation()
                    self.flushOwedLayoutRefresh()
                }
                self.scheduleHeldClockClick()
            case .failure(let error):
                if VisibilityRestrictionRefusal.matches(error) {
                    NSLog("NativeVisibility: activation refused for good: \(error.localizedDescription)")
                    self.latchBlockedByOS()
                    return completion(false)
                }
                AppLog.publicLine("NativeVisibility: macOS refused the new hide list")
                NSLog("NativeVisibility: activation failed: \(error.localizedDescription)")
                if keepingHeldOnFailure, self.assertion != nil, !self.presentation.isOn {
                    self.assertionGeneration = generation
                    let deferDrain = self.state == .calibrating
                    completion(false)
                    if !deferDrain {
                        self.drainQueuedActivation()
                        self.flushOwedLayoutRefresh()
                    }
                    self.scheduleHeldClockClick()
                    return
                }
                self.releaseAssertion()
                self.presentationHideFailed()
                completion(false)
                // releaseAssertion clears the queue; nothing to drain.
            }
        }
    }

    private func drainQueuedActivation() {
        guard let hold = queuedHold else { return }
        let keeping = queuedKeepingHeldOnFailure
        let completion = queuedCompletion
        queuedHold = nil
        queuedKeepingHeldOnFailure = false
        queuedCompletion = nil
        beginActivation(hold, keepingHeldOnFailure: keeping, completion: completion ?? { _ in })
    }

    // macOS refused the restriction for good: this version of macOS does not let
    // Hidden Bar hide icons. Fails open, then stays unavailable so no later
    // collapse, expand or auto-collapse asks again. Settings hears it live.
    private func latchBlockedByOS() {
        guard !isHidingBlockedByOS else { return }
        isHidingBlockedByOS = true
        AppLog.publicLine("NativeVisibility: this version of macOS blocked the menu-bar visibility restriction, so Hidden Bar cannot hide icons")
        releaseAssertion()
        presentationHideFailed()
        // A bar that was collapsed when the refusal came is shown to the controller as expanded.
        barOpenedAfterFailedHold()
        state = .unavailable
        Self.hidingBlockedByOS = true
        NotificationCenter.default.post(name: .visibilityBlockedByOSChanged, object: nil)
    }

    // True once any engine in this process latched a refusal; Settings reads it.
    static private(set) var hidingBlockedByOS = false

    // The always-hidden separator is taken out of the bar while its section is
    // hidden; a zero-width item would still be there and clickable.
    private func setSeparatorsVisible(_ visible: Bool) {
        alwaysHiddenSeparatorTakenOut = !visible
        let shown = visible && alwaysHiddenEnabled
        items?.alwaysHiddenItem?.length = shown ? expandedLength : 0
        items?.alwaysHiddenItem?.isVisible = shown
    }

    // Any arrangement works: whatever sits left of the arrow is the hidden section.
    var isArrangementValid: Bool {
        return true
    }

    // Launch waits until AppKit has put the arrow on the status-item side of a
    // menu bar. A left-edge autosave ghost (midX≈16) must not drive a read: it
    // corrupts pinned sections and leaves force-hidden system icons visible.
    var isArrangementKnown: Bool {
        guard let arrow = items?.toggleItem, let frame = itemFrame(arrow) else { return false }
        return Self.isPlausibleArrowFrame(frame, displays: displays(), isLTR: isLTR())
    }

    /// The bar as the user sees it, left to right, with the arrow marked where it
    /// sits. A section list cannot show an icon parked on the wrong side of the
    /// arrow, which is what makes a bar look shuffled after macOS reflows it.
    static func describeBarOrder(_ inventory: [MenuBarInventoryItem], arrow: CGRect,
                                 own: String?) -> String {
        var parts: [(x: CGFloat, text: String)] = []
        for item in inventory {
            if let own, item.bundleIdentifier == own { continue }
            guard !item.isUnreadable else { continue }
            let name = item.ownerName ?? item.bundleIdentifier.map {
                $0.split(separator: ".").suffix(2).joined(separator: ".")
            } ?? "?"
            parts.append((item.frame.midX, "\(name)@\(Int(item.frame.midX))"))
        }
        parts.append((arrow.midX, "ARROW@\(Int(arrow.midX))"))
        return parts.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ")
    }

    /// Status items sit on the trailing half of the menu bar. Reject the
    /// near-leading-edge frames macOS briefly reports before placement settles
    /// (historically midX≈16); those reads rewrite pins into always-hidden and
    /// a launch collapse then looks like "every icon disappeared".
    static func isPlausibleArrowFrame(_ frame: CGRect, displays: [MenuBarDisplay], isLTR: Bool) -> Bool {
        // Unknown geometry: do not treat as placed (empty list used to skip the
        // check and let a left-edge ghost rewrite pins).
        guard !displays.isEmpty else { return false }
        guard let screen = MenuBarDisplay.containing(appKitFrame: frame, in: displays)
                ?? displays.first(where: { $0.appKitFrame.intersects(frame) }) else {
            return false
        }
        let mid = frame.midX
        let bar = screen.appKitFrame
        let edgeSlack: CGFloat = 64
        // Always reject the primary leading-edge autosave ghost (midX≈16), even
        // when layout direction is still wrong (Constant defaulted to RTL and
        // accepted x≈17 as a "placed" arrow; first launch then hid every icon).
        if mid <= bar.minX + edgeSlack { return false }
        if isLTR {
            return mid > bar.midX
        }
        if mid >= bar.maxX - edgeSlack { return false }
        return mid < bar.midX
    }

    // macOS reports a status item it has not put in the bar yet at the left edge
    // of the display: (0, 0) on macOS 26 (#336), midX 16 at launch on a crowded
    // 27.2 bar (#584). No status item sits within its own width of that edge in
    // either direction: the Apple menu holds it left to right, macOS's own items
    // right to left. An arrow on no display is left to the caller.
    static func isPlaced(arrow frame: CGRect, displays: [MenuBarDisplay]) -> Bool {
        let leftEdge: CGFloat
        if let display = MenuBarDisplay.containing(appKitFrame: frame, in: displays) {
            leftEdge = display.appKitFrame.minX
        } else if displays.isEmpty {
            leftEdge = 0
        } else {
            return true
        }
        return frame.minX >= leftEdge + max(frame.width, 1)
    }

    // Why the always-hidden separator's frame cannot place the always-hidden
    // boundary; nil when it can. It must be in the bar, on a display, placed like
    // the arrow, and on the hidden side of the arrow.
    static func alwaysHiddenSeparatorDistrust(frame: CGRect?, isInBar: Bool, arrow: CGRect,
                                              displays: [MenuBarDisplay], isLTR: Bool) -> String? {
        guard let frame = frame else { return "no frame" }
        guard isInBar else { return "the item is not in the bar" }
        if !displays.isEmpty, MenuBarDisplay.containing(appKitFrame: frame, in: displays) == nil {
            return "on no display"
        }
        guard isPlaced(arrow: frame, displays: displays) else { return "not placed in the menu bar yet" }
        // Frames on two displays do not compare: the arrow's display is the one read from.
        if let arrowDisplay = MenuBarDisplay.containing(appKitFrame: arrow, in: displays),
           MenuBarDisplay.containing(appKitFrame: frame, in: displays) != arrowDisplay {
            return "on another display than the arrow"
        }
        let towardHiddenSide = isLTR ? arrow.midX - frame.midX : frame.midX - arrow.midX
        guard towardHiddenSide > 0 else { return "not on the hidden side of the arrow" }
        return nil
    }

    var isAlwaysHiddenSeparatorPlaced: Bool {
        return MenuBarOrder.isItem(items?.alwaysHiddenItem, onHiddenSideOf: items?.toggleItem)
    }

    private func releaseAssertion() {
        temporaryAllow = nil
        // The restriction is gone, so the clock works on its own again.
        if heldClockClick != nil {
            heldClockClick = nil
            logClockNote(.noRestriction)
        }
        generation += 1
        inFlightHold = nil
        queuedHold = nil
        queuedKeepingHeldOnFailure = false
        queuedCompletion = nil
        assertion?.invalidate()
        assertion = nil
        assertionBundles = []
        assertionSystemItems = Self.systemItemsToKeep
        assertionHoldsPresentation = false
        owedLayoutRefresh = false
        watchClock()
    }

    // A start expands the bar the way the arrow does (state, arrow, auto-hide),
    // without bringing Hidden Bar forward, and an expanded bar that still hides the always-hidden section shows it
    // too. A collapse in flight is left to land. Nothing else follows capture.
    private func captureActivityDidChange() {
        let isActive = captureActivity.isActive
        // Presentation mode reads the level at this moment and pauses at once.
        presentationInputsChanged()
        guard isActive != isCaptureActive else { return }
        isCaptureActive = isActive
        guard isActive, expandsWhenCaptureStarts() else { return }
        NSLog("NativeVisibility: a microphone or camera turned on; showing the whole menu bar once")
        if state == .collapsed {
            if let expandBar = expandBarForCapture { expandBar() } else { expand() }
        }
        if state == .expanded {
            revealMaximally()
        }
    }

    // Any held restriction, collapsed or expanded with the always-hidden section
    // hidden, stops the clock from opening Notification Center.
    private func watchClock() {
        clock.onClick = assertion == nil ? nil : { [weak self] location in
            self?.clockClicked(at: location)
        }
    }

    // Set by the controller to its own expand and collapse, so a clock click
    // changes the bar exactly as a click on the arrow does (state, arrow,
    // auto-collapse, activation policy). Without them the engine's own are used.
    var expandBar: (() -> Void)?
    var collapseBar: (() -> Void)?
    // The controller's expand for a microphone or camera turning on, which must
    // not take focus from the app that turned it on.
    var expandBarForCapture: (() -> Void)?
    // A collapse in flight ignores every other collapse, so one macOS never
    // answers (the section read or the restriction) would leave the arrow and
    // auto-collapse dead (#523, #524). Past this the engine gives up and shows
    // the bar; a healthy collapse takes a second or two.
    static let collapseTimeout: TimeInterval = 10
    var scheduleCollapseTimeout: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }
    private var collapseAttempt = 0

    // Leaves the bar as an activation failure does: nothing held, expanded. The
    // dropped generation makes a late answer invalidate itself.
    private func startCollapseTimeout(_ completion: @escaping (CollapseResult) -> Void) {
        collapseAttempt += 1
        let attempt = collapseAttempt
        scheduleCollapseTimeout(Self.collapseTimeout) { [weak self] in
            guard let self = self, attempt == self.collapseAttempt, self.state == .calibrating else { return }
            AppLog.publicLine("NativeVisibility: macOS did not answer the hide request; showing the whole menu bar")
            NSLog("NativeVisibility: macOS did not answer the hide request within \(Int(Self.collapseTimeout)) s; showing the whole menu bar")
            self.revealAll()
            self.state = .expanded
            completion(.unavailable)
            self.drainQueuedActivation()
        }
    }
    var clockNow: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var scheduleClockStep: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }

    private lazy var notificationCenter = NotificationCenterSession(
        now: { [weak self] in self?.clockNow() ?? 0 },
        after: { [weak self] in self?.scheduleClockStep($0, $1) },
        panelIsOpen: { [weak self] in self?.clock.isNotificationCenterOpen ?? false },
        press: { [weak self] in self?.pressClock(at: $0, mode: $1, finished: $2) ?? true },
        expand: { [weak self] in
            guard let self = self else { return }
            if let expandBar = self.expandBar { expandBar() } else { self.expand() }
        },
        collapse: { [weak self] in
            guard let self = self else { return }
            if let collapseBar = self.collapseBar { collapseBar() } else { self.collapse { _ in } }
        })

    func allowTemporarily(_ bundle: String, completion: @escaping (PaletteLift) -> Void) {
        // A collapse or an activation in flight would be cancelled by another.
        guard state != .calibrating else { return completion(.unavailable) }
        // Nothing held means nothing is hidden.
        guard assertion != nil else { return completion(.alreadyShown) }
        guard generation == assertionGeneration, visibility.isAvailable else { return completion(.unavailable) }
        // Presentation mode keeps its sensitive apps hidden, whatever asks.
        guard !isSensitiveWhilePresenting(bundle) else { return completion(.sensitive) }
        guard !assertionBundles.contains(bundle) else { return completion(.alreadyShown) }
        let before = assertionBundles
        activate(NativeHold(systemItems: assertionSystemItems, bundles: before + [bundle]), keepingHeldOnFailure: true) { [weak self] succeeded in
            guard let self = self else { return }
            if succeeded {
                self.temporaryAllow = (bundle, before)
                return completion(.lifted)
            }
            // The old list is still held, so nothing changed; if activate had to
            // release it, nothing is hidden any more.
            if self.assertion == nil { self.barOpenedAfterFailedHold() }
            completion(.unavailable)
        }
    }

    func endTemporaryAllow() {
        guard let allowed = temporaryAllow else { return }
        temporaryAllow = nil
        // An expand, a collapse or a section edit since replaced the restriction;
        // what it set stands.
        guard assertion != nil, generation == assertionGeneration, assertionBundles.contains(allowed.bundle) else { return }
        // What is wanted now, which also follows a presentation that started
        // while the app was allowed; the list held before is the fallback.
        let wanted = hold(whenBar: state, layout: layout)
            ?? NativeHold(systemItems: assertionSystemItems, bundles: allowed.before)
        activate(wanted) { _ in }
    }

    private func isSensitiveWhilePresenting(_ bundle: String) -> Bool {
        return holdsPresentationList && sensitiveApps().contains(bundle)
    }

    // Auto-collapse waits while Notification Center, opened from the clock, is open.
    var defersAutoCollapse: Bool {
        return notificationCenter.isActive
    }

    // The last read, plus apps an overflowing menu bar left out of it.
    var menuBarItemOwners: Set<String> {
        let read = layout?.sections.keys.map { $0 } ?? []
        let complete = lastCompleteLayout?.sections.keys.map { $0 } ?? []
        // Overflow allows other running apps too; observed owners and apps
        // reported by launch notifications can hold auto-hide for a popup.
        return Set(read + complete).intersection(sectionMemory.sections.keys).union(launchedSinceRead)
    }

    var hiddenSectionBundles: Set<String> {
        return Set(layout?.bundles(in: [.hidden]) ?? [])
    }

    // Set by the controller: the palette's reveal session also keeps a bar the user changed.
    var onUserChangedBar: (() -> Void)?

    func userChangedBar() {
        // The user's own expand or collapse ends the palette's lift: its app must
        // not ride along in every list after this (the session, which stops
        // restoring, never calls endTemporaryAllow).
        temporaryAllow = nil
        notificationCenter.userChangedBar()
        onUserChangedBar?()
    }

    // How long a click held back for a swap stays good (#604, #616).
    static let heldClockClickLifetime: TimeInterval = 2
    // The public line for a click that was held, dropped or replayed; tests replace it.
    var logClockNote: (ClockClickNote) -> Void = { AppLog.publicLine($0.line) }
    // The one click waiting for a swap to land, with when the user made it. A newer
    // click replaces it: two clicks on the clock are one wish to open the panel.
    private var heldClockClick: (location: CGPoint, madeAt: TimeInterval)?

    private func clockClicked(at location: CGPoint, madeAt: TimeInterval? = nil) {
        guard assertion != nil else { return logClockNote(.noRestriction) }
        // Presenting: no lift (a flash on the shared screen) and no expand (it
        // would show Notification Center to the room).
        guard !holdsPresentationList else { return logClockNote(.presenting) }
        // Not while an activation, a section read or a collapse's visibility
        // check is in flight: expanding or lifting now would cancel it, and a
        // cancelled collapse never reports back, leaving the bar stuck calibrating.
        // The click waits for it, then goes out (`replayHeldClockClick`).
        guard generation == assertionGeneration, state != .calibrating else {
            if madeAt == nil { logClockNote(.queuedDuringSwap) }
            heldClockClick = (location, madeAt ?? clockNow())
            return
        }
        NSLog("NativeVisibility: a click on the clock while \(state == .collapsed ? "collapsed; expanding" : "expanded")")
        notificationCenter.clockClicked(at: location, barCollapsed: state == .collapsed)
    }

    // After the swap's own completion has returned, so a replay that expands or
    // collapses the bar never runs inside the collapse that just finished.
    private func scheduleHeldClockClick() {
        guard heldClockClick != nil else { return }
        scheduleClockStep(0) { [weak self] in self?.replayHeldClockClick() }
    }

    private func replayHeldClockClick() {
        guard let held = heldClockClick else { return }
        // Another swap began meanwhile: it replays this one when it lands.
        guard generation == assertionGeneration, state != .calibrating else { return }
        heldClockClick = nil
        guard clockNow() - held.madeAt <= Self.heldClockClickLifetime else { return logClockNote(.expired) }
        logClockNote(.replayed)
        clockClicked(at: held.location, madeAt: held.madeAt)
    }

    // The longest the restriction may stay lifted for one press, whatever the
    // press does: the lift, the AX lookup and the panel timeout fit well inside.
    static let clockLiftHardCap: TimeInterval = 0.6
    var scheduleRestoreWatchdog: (TimeInterval, @escaping () -> Void) -> Void = {
        DispatchQueue.main.asyncAfter(deadline: .now() + $0, execute: $1)
    }

    // Replays one click on the clock. Unrestricted (the bar was expanded), the
    // clock works and is simply pressed. A restriction still held, which only
    // the expanded bar with the always-hidden section hidden keeps, is lifted
    // just long enough for the press to land and then put back; the
    // always-hidden icons can show for that moment. False while an activation
    // is in flight (the one an expand starts, say): lifting would cancel it.
    private func pressClock(at location: CGPoint, mode: ClockPressMode,
                            finished: @escaping (ClockPressOutcome) -> Void) -> Bool {
        guard assertion != nil else {
            clock.press(at: location, mode: mode, restore: {}, finished: finished)
            return true
        }
        guard generation == assertionGeneration, state != .calibrating else { return false }
        NSLog("NativeVisibility: lifting the restriction for a click on the clock")
        #if DEBUG
        ClockFlashTimeline.mark(mode == .restoreAfterPress ? "liftRequested" : "retryLiftRequested")
        #endif
        let lifted = currentHold
        releaseAssertion()
        let generation = self.generation
        var restored = false
        let restore = { [weak self] in
            guard !restored else { return }
            restored = true
            // An expand or collapse meanwhile already applied what the user wants.
            guard let self = self, generation == self.generation else { return }
            #if DEBUG
            ClockFlashTimeline.mark("reapplyRequested")
            #endif
            // What is wanted now, not what was held: presentation mode may have
            // started while the restriction was lifted.
            guard let wanted = self.hold(whenBar: self.state, layout: self.layout) ?? lifted else { return }
            self.activate(wanted) { [weak self] succeeded in
                #if DEBUG
                ClockFlashTimeline.mark("reapplyEffective")
                #endif
                guard let self = self, !succeeded else { return }
                self.barOpenedAfterFailedHold()
            }
        }
        // Never leave the bar unrestricted, even if the press never reports back.
        scheduleRestoreWatchdog(Self.clockLiftHardCap) {
            #if DEBUG
            if !restored { ClockFlashTimeline.mark("watchdog") }
            #endif
            restore()
        }
        clock.press(at: location, mode: mode, restore: restore, finished: finished)
        return true
    }

    private func observeLaunches() {
        func app(_ note: Notification) -> NSRunningApplication? {
            return note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        }
        for center in [workspaceNotifications, agentLaunches].compactMap({ $0 }) {
            workspaceObservers += [
                (center, center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                    guard let app = app(note), let bundle = app.bundleIdentifier else { return }
                    self?.applicationLaunched(bundle, pid: app.processIdentifier, bundleURL: app.bundleURL)
                }),
                (center, center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                    app(note)?.bundleIdentifier.map { self?.applicationTerminated($0) }
                })
            ]
        }
    }

    // The section of an app no read lists yet and the table does not know: it
    // stays shown until a read places it. `rememberedSection` answers the new
    // app section for it, which a collapsed hold would drop from its allow list.
    private func knownOrVisibleSection(of bundle: String) -> MenuBarSection {
        if pinsSections() {
            return pinnedSections.sections[bundle] ?? .visible
        }
        return sectionMemory.sections[bundle] ?? .visible
    }

    // A held restriction allows only the apps it was given, so an app that
    // starts meanwhile would be hidden wherever macOS puts its icon (new icons,
    // login items that start after Hidden Bar, an app quit at the last read).
    // It gets the section it was last read in, or visible if it never was.
    // An app the last read listed keeps that section.
    //
    // `pid` and `bundleURL` come from the launch notification. An XPC service or
    // an extension cannot own a status item (the inventory skips them too), so it
    // changes nothing. A known pid lets an app nothing knows yet be read alone.
    func applicationLaunched(_ bundle: String, pid: pid_t? = nil, bundleURL: URL? = nil) {
        guard bundle != ownBundleIdentifier,
              !MenuBarLayoutResolver.systemItemOwners.contains(bundle) else { return }
        if let bundleURL, !AccessibilityMenuBarInventory.mayOwnStatusItems(bundleURL: bundleURL, bundleIdentifier: bundle) {
            return
        }
        let isNew = layout?.sections[bundle] == nil && !isRemembered(bundle)
        launchedSinceRead.insert(bundle)
        if isNew {
            if AppDefaults.allowsHostSideEffects {
                NotificationCenter.default.post(name: .menuBarNewStatusIconExpected, object: nil)
            }
            if let pid { scheduleLaunchReads(of: bundle, pid: pid) }
        }
        guard var layout = layout, layout.sections[bundle] == nil else { return }
        layout.sections[bundle] = rememberedSection(of: bundle)
        self.layout = layout
        reconcileHold()
    }

    // Whether a section is saved for the app: its pinned one with the beta on,
    // else where it was last read.
    private func isRemembered(_ bundle: String) -> Bool {
        return (pinsSections() ? pinnedSections.sections[bundle] : sectionMemory.sections[bundle]) != nil
    }

    // The section of an app no read lists yet: its pinned one with the beta on,
    // else where it was last read; visible when neither knows it.
    private func rememberedSection(of bundle: String) -> MenuBarSection {
        if pinsSections() {
            return pinnedSections.sections[bundle] ?? PinnedSectionResolver.newAppSection
        }
        return sectionMemory.sections[bundle] ?? .visible
    }

    // A running app the read did not list, although Hidden Bar knows its section
    // (pinned, or where it was last read), keeps that section. An app is left
    // out of a read when its items are not in Accessibility at that moment: the
    // menu bar auto-hidden, or the app's icon not back yet after a launch or a
    // relaunch of Hidden Bar. Without this it was out of the allow list until
    // the next read, which an always-hidden section held on expand never
    // allows: the arrow showed nothing. Apps Hidden Bar never saw are left
    // out, as before. Returns the bundles filled in.
    @discardableResult
    private func fillRunningAppsTheReadMissed(_ layout: inout MenuBarLayout) -> [String] {
        let known = pinsSections() ? pinnedSections.sections : sectionMemory.sections
        var filled: [String] = []
        for bundle in runningBundleIdentifiers() where layout.sections[bundle] == nil
            && bundle != ownBundleIdentifier
            && !MenuBarLayoutResolver.systemItemOwners.contains(bundle) {
            guard let section = known[bundle] else { continue }
            layout.sections[bundle] = section
            filled.append(bundle)
        }
        return filled.sorted()
    }

    // Preferences changed the pinned sections: apply them to the held
    // restriction at once. A collapse or expand in flight applies them when it
    // lands. Apps no read listed yet keep the section they were given.
    // A ⌘-drag in the menu bar just ended, so the bar is on screen even when
    // macOS auto-hides it. Pinned sections only: without them every collapse
    // reads the positions anyway.
    // - Nothing held: a full read, cached for the next collapse, which keeps it
    //   when that collapse finds the menu bar hidden.
    // - A restriction held (collapsed, or expanded with the always-hidden
    //   section hidden): the apps it hides report stale frames, so only the
    //   apps it shows are read. Those sit where the user just put them, left or
    //   right of the arrow; the always-hidden separator is out of the bar then,
    //   so that section is changed by Option-click and a drag, or in Settings.
    func menuBarRearranged() {
        guard pinsSections(), inventory.isAuthorized, state != .calibrating,
              inFlightHold == nil, !holdsPresentationList else { return }
        guard assertion != nil else {
            guard state == .expanded else { return }
            followMovedIconsOnNextRead = true
            return withLayout { _ in }
        }
        guard generation == assertionGeneration,
              let arrow = items?.toggleItem, let boundary = itemFrame(arrow),
              Self.isPlaced(arrow: boundary, displays: displays()) else { return }
        // An app the palette lifted shows only for now, wherever macOS put it.
        let shown = Set(assertionBundles).subtracting(temporaryAllow.map { [$0.bundle] } ?? [])
        let generation = self.generation
        inventory.snapshot { [weak self] inventory in
            guard let self = self, generation == self.generation, self.assertion != nil,
                  Set(self.assertionBundles).isSuperset(of: shown) else { return }
            guard !self.inventory.menuBarWasHiddenAtLastSnapshot else {
                NSLog("NativeVisibility: the menu bar was hidden when the drag was read; sections unchanged")
                return
            }
            let read = MenuBarLayoutResolver.resolve(inventory: inventory,
                                                     separatorFrame: boundary,
                                                     alwaysHiddenSeparatorFrame: nil,
                                                     displays: self.displays(),
                                                     isLTR: self.isLTR(),
                                                     excludingBundle: self.ownBundleIdentifier)
            let positions = read.sections.filter { shown.contains($0.key) }
            guard !positions.isEmpty else { return }
            var observed = self.sectionMemory.sections
            var table = self.pinnedSections.sections
            let before = table
            // Read with the always-hidden separator out of the bar.
            _ = PinnedSectionResolver.resolve(read: positions,
                                              launchedSinceRead: self.launchedSinceRead,
                                              ignoringDrags: self.ignoredDrags(),
                                              followMovedIcons: true,
                                              knowsAlwaysHidden: !self.alwaysHiddenEnabled,
                                              observed: &observed, table: &table)
            self.sectionMemory.sections = observed
            self.launchedSinceRead.subtract(positions.keys)
            let changed = table.filter { before[$0.key] != $0.value }
            guard !changed.isEmpty else { return }
            NSLog("NativeVisibility: a ⌘-drag moved \(changed.keys.sorted().map { "\($0) to \(table[$0]!)" })")
            self.pinnedSections.sections = table
            self.pinnedSectionsDidChange()
            // Settings › Icons and the catalog follow the table; the controller,
            // which passes this notification on to the engine, skips its own.
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: self)
        }
    }

    func pinnedSectionsDidChange() {
        if pinsSections() {
            let table = pinnedSections.sections
            // An app removed from the table must not come back through an earlier
            // read: an overflowing read borrows from the last complete one, and the
            // resolver would add the app to the table again. A launched app stays.
            let listed = { [launchedSinceRead] (bundle: String) in table[bundle] != nil || launchedSinceRead.contains(bundle) }
            if var complete = lastCompleteLayout {
                complete.sections = complete.sections.filter { listed($0.key) }
                lastCompleteLayout = complete
            }
            if var layout = layout {
                layout.sections = layout.sections.filter { listed($0.key) }
                for bundle in layout.sections.keys {
                    if let pinned = table[bundle] { layout.sections[bundle] = pinned }
                }
                self.layout = layout
                NSLog("NativeVisibility: pinned sections changed; visible \(layout.bundles(in: [.visible])), hidden \(layout.bundles(in: [.hidden])), always hidden \(layout.bundles(in: [.alwaysHidden]))")
            }
            // The remembered sections too: `sectionMap` unions them in, so a
            // removed app would still reach the allow-list through its last read
            // even with both read caches pruned above. An empty table means
            // nothing has been pinned or read yet (launch, or the beta just
            // turned on), and the memory is what places an app that starts while
            // hiding, so it is left alone then.
            if !table.isEmpty {
                sectionMemory.sections = sectionMemory.sections.filter { listed($0.key) }
                for (bundle, section) in table {
                    sectionMemory.sections[bundle] = section
                }
            }
        }
        switch state {
        case .collapsed, .calibrating:
            // Supersede / queue so Force Hide lands even mid-collapse (FancyTool
            // queues the latest allow-list instead of dropping it).
            reconcileHold(superseding: true)
        case .expanded:
            applyExpandedPresentation()
        case .unavailable:
            break
        }
    }

    func applicationTerminated(_ bundle: String) {
        launchedSinceRead.remove(bundle)
        launchReads[bundle] = nil
    }

    private func scheduleLaunchReads(of bundle: String, pid: pid_t) {
        // Held back: with nothing restricted the next collapse reads every app.
        guard assertion != nil, inventory.isAuthorized, !holdsPresentationList else { return }
        launchReadCount += 1
        launchReads[bundle] = launchReadCount
        attemptLaunchRead(of: bundle, pid: pid, token: launchReadCount, attempt: 0)
    }

    private func attemptLaunchRead(of bundle: String, pid: pid_t, token: Int, attempt: Int) {
        guard attempt < Self.launchReadWaits.count else {
            if launchReads[bundle] == token { launchReads[bundle] = nil }
            NSLog("NativeVisibility: no status item found for a launched app after \(Self.launchReadWaits.count) reads; the next collapse reads it")
            return
        }
        scheduleLaunchRead(Self.launchReadWaits[attempt]) { [weak self] in
            guard let self = self, self.launchReads[bundle] == token else { return }
            // Nothing held any more: the next collapse reads every app.
            guard self.assertion != nil else {
                self.launchReads[bundle] = nil
                return
            }
            // A swap, collapse or presentation in flight, or a bar that is not
            // placed: wait for the next read rather than give up.
            guard self.state != .calibrating, self.inFlightHold == nil, self.generation == self.assertionGeneration,
                  !self.holdsPresentationList, self.inventory.isAuthorized,
                  let arrow = self.items?.toggleItem, let boundary = self.itemFrame(arrow),
                  Self.isPlaced(arrow: boundary, displays: self.displays()) else {
                return self.attemptLaunchRead(of: bundle, pid: pid, token: token, attempt: attempt + 1)
            }
            self.inventory.snapshot(pid: pid) { [weak self] found in
                guard let self = self, self.launchReads[bundle] == token else { return }
                let ours = found.filter { $0.bundleIdentifier == bundle }
                guard !ours.isEmpty, self.assertion != nil else {
                    return self.attemptLaunchRead(of: bundle, pid: pid, token: token, attempt: attempt + 1)
                }
                self.launchReads[bundle] = nil
                self.launchRead(bundle, items: ours, boundary: boundary)
            }
        }
    }

    // Takes in the items one launched app showed. Its position says little: macOS
    // puts a new icon far left, and an app the restriction hides reports a stale
    // one. With pinned sections the position only feeds the resolver, which keeps
    // a start from counting as a drag (`launchedSinceRead`) and gives a new app
    // the section new apps get. Without them nothing places an app by position
    // before the next whole read, so it keeps the section it had and stays shown.
    // Settings › Icons and the catalog hear of it either way.
    private func launchRead(_ bundle: String, items found: [MenuBarInventoryItem], boundary: CGRect) {
        var section = rememberedSection(of: bundle)
        var tableChanged = false
        if pinsSections() {
            var read: [String: MenuBarSection] = [bundle: section]
            // Only an app the held list allows reports a fresh position. An app
            // the table does not know yet reports one too: its found items are
            // the only position it has, and an overflowing read can leave it
            // out of the held list (a missed app is filled as a new app).
            if assertionBundles.contains(bundle) || pinnedSections.sections[bundle] == nil {
                let resolved = MenuBarLayoutResolver.resolve(inventory: found, separatorFrame: boundary,
                                                             alwaysHiddenSeparatorFrame: nil, displays: displays(),
                                                             isLTR: isLTR(), excludingBundle: ownBundleIdentifier)
                read = resolved.sections.isEmpty ? read : resolved.sections
            }
            var observed = sectionMemory.sections
            var table = pinnedSections.sections
            let before = table
            // Read with the always-hidden separator out of the bar.
            section = PinnedSectionResolver.resolve(read: read, launchedSinceRead: launchedSinceRead,
                                                    ignoringDrags: ignoredDrags(),
                                                    knowsAlwaysHidden: !alwaysHiddenEnabled,
                                                    observed: &observed, table: &table)[bundle] ?? section
            sectionMemory.sections = observed
            pinnedSections.sections = table
            tableChanged = table != before
        }
        var merged = layout ?? MenuBarLayout(sections: [:])
        merged.sections[bundle] = section
        layout = merged
        NSLog("NativeVisibility: a launched app showed its status item while a restriction is held; it is \(section)")
        onLaunchRead?(MenuBarLayout(sections: [bundle: section]), found)
        if tableChanged {
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: self)
        }
        reconcileHold()
    }

    // Swaps the held restriction for the one wanted now: it also allows apps
    // placed since it was activated, and follows presentation mode and the
    // sensitive apps. Not while anything is in flight; the collapse or expand
    // that lands calls this again. Every re-activation comes through here, so
    // the list is always computed from the current state, never from the event.
    //
    // Presentation mode supersedes an activation in flight (a swap is safe to
    // replace: the older list is invalidated when it lands); a launch waits.
    private func reconcileHold(superseding: Bool = false) {
        // Mid-collapse (calibrating) still queues when superseding: activate() will
        // hold the wish until the in-flight assertion lands.
        guard assertion != nil || (superseding && inFlightHold != nil) else { return }
        if state == .calibrating, !superseding { return }
        guard superseding || generation == assertionGeneration else { return }
        if state == .expanded, pauseBlocker(in: layout) != nil {
            return revealAll()
        }
        let bar: MenuBarEngineState = state == .calibrating ? .collapsed : state
        guard let wanted = hold(whenBar: bar, layout: layout), wanted != (inFlightHold ?? currentHold) else { return }
        NSLog("NativeVisibility: holding \(wanted.bundles.count) apps (was \(assertionBundles.count)); newly allowed \(Set(wanted.bundles).subtracting(assertionBundles).sorted())")
        activate(wanted, keepingHeldOnFailure: true) { [weak self] succeeded in
            guard let self = self else { return }
            guard !succeeded else {
                // What is wanted may have changed while this was in flight.
                return self.reconcileHold()
            }
            // Kept: the apps already held stay hidden, and the next launch tries again.
            if self.assertion == nil { self.barOpenedAfterFailedHold() }
        }
    }

    // A re-activation failed and nothing is held, so the whole bar shows. The
    // controller hears it as an expand (arrow, auto-hide timer and its retry
    // budget); changing the state alone would leave a collapsed arrow and no timer.
    private func barOpenedAfterFailedHold() {
        if state == .collapsed {
            if let notify = expandBarForCapture ?? expandBar { notify() } else { expand() }
        }
        state = isHidingBlockedByOS ? .unavailable : .expanded
        setSeparatorsVisible(true)
    }

    // What a hold in progress or one that has just landed may still owe
    // presentation mode: paused means the bar must not stay collapsed.
    private func settleHold() {
        if presentation.isOn, currentPhase() == .paused, state == .collapsed {
            return liftForCapture()
        }
        reconcileHold()
    }

    var currentHold: NativeHold? {
        return assertion == nil ? nil : NativeHold(systemItems: assertionSystemItems, bundles: assertionBundles)
    }

    // The one place that says what a restriction allows, besides Hidden Bar
    // itself. nil: nothing to hold (no layout read yet, or nothing settled).
    //
    // The app the palette lets show for its open session stays in the list through
    // every re-activation (a launch, a presentation starting), unless it is a
    // sensitive app while presenting.
    private func hold(whenBar bar: MenuBarEngineState, layout: MenuBarLayout?) -> NativeHold? {
        guard let base = baseHold(whenBar: bar, layout: layout) else { return nil }
        guard let allowed = temporaryAllow, !isSensitiveWhilePresenting(allowed.bundle),
              !base.bundles.contains(allowed.bundle) else { return base }
        return NativeHold(systemItems: base.systemItems, bundles: base.bundles + [allowed.bundle])
    }

    private func baseHold(whenBar bar: MenuBarEngineState, layout: MenuBarLayout?) -> NativeHold? {
        let presenting = holdsPresentationList
        // Presentation keeps every non-force-hidden system token (backlog: narrow to clock+battery).
        let presentationSystem = SystemItemAllowList.allowed(
            overrides: systemSections.allowListOverrides.mapValues { $0 == .forcedHidden ? .forcedHidden : .visible },
            bar: .expanded(showAlwaysHidden: true))
        let systemItems = presenting ? presentationSystem : systemAllowList(for: bar)
        let groups = sectionMap(layout: layout)
        switch bar {
        case .collapsed:
            if presenting {
                return NativeHold(systemItems: presentationSystem, bundles: [])
            }
            let bundles = MenuBarSectionGroups.allowedBundles(sections: groups, bar: .collapsed)
            // With pinned sections the store is enough (FancyTool). Without pins,
            // need one arrow read so unknown running apps are not all treated visible.
            if pinsSections() {
                return NativeHold(systemItems: systemItems, bundles: bundles)
            }
            guard layout != nil else { return nil }
            return NativeHold(systemItems: systemItems, bundles: bundles)
        case .expanded:
            let barState = sectionBarState(for: .expanded)
            var bundles = MenuBarSectionGroups.allowedBundles(sections: groups, bar: barState)
            if presenting {
                // The sensitive apps stay hidden, also when the user put one in
                // the visible section.
                let sensitive = sensitiveApps()
                bundles = bundles.filter { !sensitive.contains($0) }
                return NativeHold(systemItems: presentationSystem, bundles: bundles)
            }
            // No layout and nothing to keep restricted → caller may revealAll.
            if layout == nil, !hasForcedHidden, !hidesAlwaysHiddenSection {
                return nil
            }
            // Force-hide (or always-hidden still tucked) keeps a hold; bundles come
            // from the section universe, never an empty fallback.
            return NativeHold(systemItems: systemItems, bundles: bundles)
        case .calibrating, .unavailable:
            return nil
        }
    }

    // MARK: - Presentation mode

    // Starts and stops come from the user (shortcut, arrow menu, capsule), the
    // mirror trigger from the display notice, and the pause from the capture
    // monitor. Each only records its input; the phase decides the rest.
    var isPresentationOn: Bool { return presentation.isOn }
    var presentationCause: PresentationCause? { return presentation.cause }

    func startPresentation() {
        presentation.startManually()
        presentationInputsChanged()
    }

    func stopPresentation() {
        presentation.stop()
        presentationInputsChanged()
    }

    // "Hide again" on the paused capsule: the camera or microphone is still on and
    // the user wants the list held anyway. A later capture start pauses again.
    func resumePresentationHiding() {
        guard presentation.isOn, currentPhase() == .paused else { return }
        resumePresentationHiding(collapsing: true)
    }

    private func resumePresentationHiding(collapsing: Bool) {
        presentation.resumeHiding()
        if collapsing {
            presentationInputsChanged()
        } else {
            notePhaseChange()
        }
    }

    func presentationMirrorChanged(_ mirror: PresentationMirror?) {
        guard mirror != presentation.mirror else { return }
        presentation.mirrorChanged(mirror)
        presentationInputsChanged()
    }

    // The sensitive set changed in Preferences: apply it to the held list.
    func sensitiveAppsDidChange() {
        // Only a presentation holds a list that depends on them; every other
        // preference change reaches this too and must leave the hold alone.
        guard holdsPresentationList else { return }
        reconcileHold(superseding: true)
    }

    // The phase, with the capture level read at this moment.
    func currentPhase() -> PresentationPhase {
        // Off is the common case: read the monitor only while a mode is on.
        // The pause follows the same switch as the main bar (1.12): "show the whole
        // bar when a camera or microphone turns on". Off, it never pauses.
        return presentation.resolve(captureActive: presentation.isOn && captureActivity.isActive,
                                    pausesForCapture: expandsWhenCaptureStarts(), now: clockNow())
    }

    // Presenting and still trying to hide (also after a refusal, so the next
    // collapse tries the strict list again).
    private var holdsPresentationList: Bool {
        let phase = currentPhase()
        return phase == .presenting || phase == .couldNotHide
    }

    // Apps a restriction held now keeps hidden although Hidden Bar knows them.
    var presentationHiddenBundles: [String] {
        guard assertion != nil, let layout = layout else { return [] }
        return layout.sections.keys.filter { !assertionBundles.contains($0) }.sorted()
    }

    private func presentationInputsChanged() {
        let previous = seenPhase
        // Reads the capture level first: the resume wait counts from it.
        let phase = currentPhase()
        scheduleResumeCheck()
        guard phase != previous else { return }
        seenPhase = phase
        NSLog("NativeVisibility: presentation mode \(previous) -> \(phase)")
        onPresentationChange?(phase)
        switch phase {
        case .paused:
            liftForCapture()
        case .presenting, .couldNotHide:
            // On, or on again after a pause: the bar goes back to hidden.
            if state == .collapsed {
                reconcileHold(superseding: true)
            } else if state == .expanded || state == .unavailable {
                if let collapseBar = collapseBar { collapseBar() } else { collapse { _ in } }
            }
        case .off:
            if state == .expanded {
                (hidesAlwaysHiddenSection || hasForcedHidden) ? reconcileHold(superseding: true) : revealAll()
            } else if state == .collapsed, hold(whenBar: .collapsed, layout: layout) == nil {
                // No read to take the normal list from: show the bar rather than
                // leave the strict list held with the mode off.
                if let expandBar = expandBar { expandBar() } else { expand() }
            } else {
                reconcileHold(superseding: true)
            }
        }
    }

    // A microphone or camera turned on: the restriction hides the capsule naming
    // the app that uses it, so it is lifted once.
    private func liftForCapture() {
        NSLog("NativeVisibility: presentation mode paused: a microphone or camera is on; showing the whole menu bar")
        if state == .collapsed {
            if let expandBar = expandBarForCapture { expandBar() } else { expand() }
        }
        if state == .expanded {
            revealMaximally()
        }
    }

    // Capture goes quiet before the resume delay ends, so no event follows it.
    private func scheduleResumeCheck() {
        guard let wait = presentation.resumeWait(now: clockNow()) else { return }
        scheduleClockStep(wait + 0.05) { [weak self] in
            self?.presentationInputsChanged()
        }
    }

    // A hold that was meant to hide everything did not land: icons are showing,
    // and the capsule must say so instead of "Presenting".
    private func presentationHideFailed() {
        guard holdsPresentationList else { return }
        presentation.hideDidFail()
        notePhaseChange()
    }

    private func collapseFinished(_ result: CollapseResult) {
        guard presentation.isOn else { return }
        switch result {
        case .collapsed, .collapsedNothingHidden:
            presentation.hideDidSucceed()
        case .unavailable, .refused:
            if holdsPresentationList { presentation.hideDidFail() }
        }
        notePhaseChange()
    }

    private func notePhaseChange() {
        let phase = currentPhase()
        guard phase != seenPhase else { return }
        seenPhase = phase
        onPresentationChange?(phase)
    }

    // No Accessibility, so no layout: the strict list needs only Hidden Bar's own
    // bundle, so a presentation still hides.
    private func holdPresentationListUnread(_ completion: @escaping (CollapseResult) -> Void) {
        guard let wanted = hold(whenBar: .collapsed, layout: nil) else { return completion(.unavailable) }
        state = .calibrating
        startCollapseTimeout(completion)
        activate(wanted) { [weak self] succeeded in
            guard let self = self else { return }
            if !succeeded, self.isHidingBlockedByOS { return completion(.refused(.macOSBlocksHiding)) }
            self.state = succeeded ? .collapsed : .expanded
            if succeeded { self.setSeparatorsVisible(false) }
            completion(succeeded ? .collapsed : .unavailable)
        }
    }

    // Logged when the reason changes, so a retried collapse does not spam.
    // `line` is the public line (static, so no user data); `detail`, when the
    // reason carries data such as a path or app names, stays in the private line.
    private func logUnavailableOnce(_ line: StaticString, detail: String? = nil) {
        let reason = detail ?? "\(line)"
        guard reason != lastUnavailableReason else { return }
        lastUnavailableReason = reason
        AppLog.publicLine(line)
        if let detail {
            NSLog("NativeVisibility: hiding unavailable: \(detail)")
        }
    }

    private func logActivatedHold(_ hold: NativeHold, presenting: Bool) {
        let bar = sectionBarState(for: state)
        AppLog.publicDiagnostic(
            "NativeVisibility: hold apps=\(hold.bundles.count) tokens=\(hold.systemItems.count) "
                + "engine=\(state) bar=\(bar) presenting=\(presenting) "
                + "tuckAlwaysHidden=\(tuckAlwaysHiddenOnNextExpandedHold) "
                + "hideAlwaysHidden=\(hidesAlwaysHiddenSection) pins=\(pinsSections())"
        )
        let previous = Set(assertionBundles)
        let current = Set(hold.bundles)
        let added = current.subtracting(previous).sorted()
        let removed = previous.subtracting(current).sorted()
        if !added.isEmpty {
            AppLog.publicDiagnostic("NativeVisibility: newly allowed \(added.joined(separator: ","))")
        }
        if !removed.isEmpty {
            AppLog.publicDiagnostic("NativeVisibility: no longer allowed \(removed.joined(separator: ","))")
        }
        for chunk in Self.diagnosticChunks(hold.bundles.sorted().joined(separator: ","), prefix: "NativeVisibility: bundles ") {
            AppLog.publicDiagnostic(chunk)
        }
    }

    private static func diagnosticChunks(_ payload: String, prefix: String, maxLength: Int = 900) -> [String] {
        guard !payload.isEmpty else {
            return ["\(prefix)(none)"]
        }
        var chunks: [String] = []
        var start = payload.startIndex
        while start < payload.endIndex {
            let end = payload.index(start, offsetBy: maxLength, limitedBy: payload.endIndex) ?? payload.endIndex
            chunks.append(prefix + String(payload[start..<end]))
            start = end
        }
        return chunks
    }

    // Checks whether macOS hid a system extra the allow-list could only try to
    // keep, and remembers the ones it did. By default the bar stays collapsed
    // and the check only feeds the Preferences note. With the opt-in, the
    // restriction is dropped and later collapses keep the bar whole while such an
    // extra is right of the arrow, instead of flashing it hidden.
    // `completion` also names the extras macOS hid when it fails open for them.
    private func checkStillShown(_ expected: [String], completion: @escaping (Bool, [String]) -> Void) {
        let unchecked = expected.filter { !unkeepableSystemItems.contains($0) }
        guard !unchecked.isEmpty else { return completion(true, []) }
        let sorted = unchecked.sorted()
        let now = clockNow()
        if sorted == lastSystemVisibilityCheckItems,
           now - lastSystemVisibilityCheckUptime < Self.systemVisibilityCheckInterval {
            return completion(true, [])
        }
        let pauses = pausesHidingForUnkeepableItems()
        if !pauses {
            completion(true, [])
        }
        let generation = self.generation
        scheduleVisibilityCheck { [weak self] in
            guard let self = self, generation == self.generation else { return }
            self.inventory.snapshot(onlyBundles: Set(MenuBarLayoutResolver.systemItemOwners)) { [weak self] inventory in
                guard let self = self, generation == self.generation else { return }
                self.lastSystemVisibilityCheckUptime = self.clockNow()
                self.lastSystemVisibilityCheckItems = sorted
                let missing = MenuBarLayoutResolver.missingSystemItems(unchecked, in: inventory)
                if !missing.isEmpty {
                    self.rememberUnkeepable(missing)
                }
                guard pauses else {
                    if !missing.isEmpty {
                        NSLog("NativeVisibility: macOS also hides \(missing) although they sit right of the arrow")
                    }
                    return
                }
                guard missing.isEmpty else {
                    NSLog("NativeVisibility: macOS hid \(missing) although they sit right of the arrow; keeping the bar whole while they are there")
                    self.releaseAssertion()
                    return completion(false, missing)
                }
                completion(true, [])
            }
        }
    }

    // What Preferences shows as "macOS 27 also hides".
    static private(set) var knownUnkeepableSystemItems: [String] = []
    // Same, for apps run from outside an Applications folder, by name.
    static private(set) var knownUnkeepableApps: [String] = []

    private func rememberUnkeepable(_ identifiers: [String]) {
        unkeepableSystemItems.formUnion(identifiers)
        Self.knownUnkeepableSystemItems = unkeepableSystemItems.sorted()
        NotificationCenter.default.post(name: .unkeepableSystemItemsChanged, object: nil)
    }

    // "com.apple.menuextra.now-playing" -> "Now Playing".
    static func displayName(ofSystemItem identifier: String) -> String {
        // "live-activity-pill-com.apple.ClockAngel": the app part is not a name to show.
        if identifier.hasPrefix("live-activity-pill") { return "Live Activity" }
        let known = ["focusmode": "Focus", "now-playing": "Now Playing", "user": "User",
                     "siri": "Siri", "stagemanager": "Stage Manager", "timemachine": "Time Machine"]
        let name = identifier.components(separatedBy: ".").last ?? identifier
        return known[name] ?? name.replacingOccurrences(of: "-", with: " ").capitalized
    }
}

// NSWorkspace posts didLaunch/didTerminateApplication only for apps with a
// Dock icon, and most menu-bar apps are agents (LSUIElement) it skips. Watching
// runningApplications sees every app; this posts the agents' starts and quits
// as those same notifications. Apps with a Dock icon are left to NSWorkspace,
// so no start is reported twice or out of order.
final class AgentLaunchNotifications: NotificationCenter, @unchecked Sendable {
    private var observation: NSKeyValueObservation?

    init(workspace: NSWorkspace = .shared, isActive: @escaping () -> Bool) {
        super.init()
        observation = workspace.observe(\.runningApplications, options: [.old, .new]) { [weak self] _, change in
            guard let self = self, isActive() else { return }
            let notes = Self.notifications(kind: change.kind, inserted: change.newValue ?? [], removed: change.oldValue ?? [],
                                           isAgent: {
                                               Self.reports(activationPolicy: $0.activationPolicy, bundleURL: $0.bundleURL,
                                                            bundleIdentifier: $0.bundleIdentifier)
                                           })
            DispatchQueue.main.async {
                for (name, app) in notes {
                    self.post(name: name, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: app])
                }
            }
        }
    }

    // Reported with or without pinned sections: without them, the launch
    // handling for apps that start while collapsed (#446) misses every agent.
    static func isActive(pinnedSectionsEnabled: Bool) -> Bool {
        return true
    }

    // An agent that can own a status item. XPC services and extensions (WebKit
    // helpers, widgets) start by the dozen and own none; the inventory skips
    // them, and reporting them swapped the held list and read the bar for nothing
    // (#604, #618). Same test as the inventory's, so the two never disagree.
    static func reports(activationPolicy: NSApplication.ActivationPolicy, bundleURL: URL?, bundleIdentifier: String?) -> Bool {
        return activationPolicy != .regular
            && AccessibilityMenuBarInventory.mayOwnStatusItems(bundleURL: bundleURL, bundleIdentifier: bundleIdentifier)
    }

    static func notifications<App>(kind: NSKeyValueChange, inserted: [App], removed: [App],
                                   isAgent: (App) -> Bool) -> [(Notification.Name, App)] {
        switch kind {
        case .insertion:
            return inserted.filter(isAgent).map { (NSWorkspace.didLaunchApplicationNotification, $0) }
        case .removal:
            return removed.filter(isAgent).map { (NSWorkspace.didTerminateApplicationNotification, $0) }
        default:
            return []
        }
    }
}

extension Notification.Name {
    // Posted on the main queue when NativeVisibilityEngine.knownUnkeepableSystemItems changes.
    static let unkeepableSystemItemsChanged = Notification.Name("unkeepableSystemItemsChanged")
    // Posted on the main queue once macOS refuses the restriction for good.
    static let visibilityBlockedByOSChanged = Notification.Name("visibilityBlockedByOSChanged")
}

@inline(__always)
private func nativeVisibilityVerbose(_ message: @autoclosure () -> String) {
    #if DEBUG
    NSLog("%@", message())
    #endif
}

#if DEBUG
// Test hooks (Debug builds only); see StatusBarController's debug extension.
extension NativeVisibilityEngine {
    // Section boundaries to use instead of the items' real positions, so a
    // harness can place sections without ⌘-dragging anything.
    static var debugBoundaryX: CGFloat?
    static var debugAlwaysHiddenX: CGFloat?
    static var debugChecksInstallLocation = false
    // Tests clear the process-wide latch Settings reads.
    static func debugResetHidingBlockedByOS() { hidingBlockedByOS = false }

    var debugState: [String: Any] {
        var sections: [String: String] = [:]
        layout?.sections.forEach { sections[$0.key] = String(describing: $0.value) }
        return [
            "assertionHeld": assertion != nil,
            "allowedBundles": assertion == nil ? [] : assertionBundles,
            "sections": sections,
            "clockWatched": clock.onClick != nil,
            "captureActive": captureActivity.isActive,
            "unprovenVisibleSystemItems": layout?.unprovenVisibleSystemItems ?? [],
            "unnameableVisibleItems": layout?.unnameableVisibleItems ?? [],
            "unkeepableSystemItems": unkeepableSystemItems.sorted(),
            "pausesHidingForUnkeepableItems": pausesHidingForUnkeepableItems(),
            "lastUnavailableReason": lastUnavailableReason ?? NSNull(),
            "displays": displays().map { NSStringFromRect($0.appKitFrame) },
            "debugBoundaryX": Self.debugBoundaryX.map { Double($0) } ?? NSNull(),
            "debugAlwaysHiddenX": Self.debugAlwaysHiddenX.map { Double($0) } ?? NSNull(),
            "clockTimeline": ClockFlashTimeline.snapshot,
            "notificationCenterSession": ["active": notificationCenter.isActive,
                                          "expandedBar": notificationCenter.expandedBar],
            "temporaryAllow": temporaryAllow?.bundle ?? NSNull(),
            "pinsSections": pinsSections(),
            "pinnedSections": pinnedSections.sections.mapValues { String(describing: $0) },
            "observedSections": sectionMemory.sections.mapValues { String(describing: $0) },
            "ignoredDrags": ignoredDrags().sorted(),
            "launchedSinceRead": launchedSinceRead.sorted(),
            "presentationPhase": String(describing: seenPhase),
            "presentationOn": presentation.isOn,
            "presentationCause": presentation.cause.map { String(describing: $0) } ?? NSNull(),
            "allowedSystemItemCount": assertion == nil ? 0 : assertionSystemItems.count
        ]
    }

    // Runs the clock-click handler the global mouse monitor would run, with the
    // replayed press posted to MenuBarAgent's process instead of the HID stream.
    func debugClockClicked(at location: CGPoint, postingTo pid: pid_t, pressingWithAX: Bool = false) {
        SystemMenuBarClock.debugPostToPid = pid
        SystemMenuBarClock.debugPressWithAX = pressingWithAX
        clock.onClick?(location)
    }
}
#endif
