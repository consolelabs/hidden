//
//  MenuBarLayout.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// Which of Hidden Bar's sections a menu-bar item belongs to, read from where the
// user ⌘-dragged it relative to the separators:
//
//     LTR:  [ always hidden ] | [ hidden ] | > [ visible ]
//                             ^            ^
//                  always-hidden separator  separator (beside the arrow)
enum MenuBarSection: Int, Comparable {
    case visible
    case hidden
    case alwaysHidden
    /// Kept out of every ordinary reveal. Only the deepest one, asked for from the
    /// always-hidden control, brings it back.
    case forcedHidden

    static func < (lhs: MenuBarSection, rhs: MenuBarSection) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
}

/// System extras MenuBarClientCore addresses by integer token (not bundle id).
/// Order matches MenuBarAgent's `MenuBarSystemItemIdentifier` (verified on 27.x).
enum MenuBarSystemModule: Int, CaseIterable {
    case battery = 0
    case bluetooth = 1
    case clock = 2
    case displays = 3
    case keyboard = 4
    case volume = 5
    case wifi = 6
    case primaryBentoBox = 7
    case bentoBox = 8
    case screenMirroring = 9

    var token: Int { rawValue }

    /// Settings rows: primary + bento Control Center share one control.
    static var settingsCases: [MenuBarSystemModule] {
        allCases.filter { $0 != .primaryBentoBox }
    }

    var displayName: String {
        switch self {
        case .battery: return "Battery".localized
        case .bluetooth: return "Bluetooth".localized
        case .clock: return "Clock".localized
        case .displays: return "Displays".localized
        case .keyboard: return "Keyboard Brightness".localized
        case .volume: return "Sound".localized
        case .wifi: return "Wi-Fi".localized
        case .primaryBentoBox, .bentoBox: return "Control Center".localized
        case .screenMirroring: return "Screen Mirroring".localized
        }
    }

    var symbolName: String {
        switch self {
        case .battery: return "battery.100"
        case .bluetooth: return "dot.radiowaves.left.and.right"
        case .clock: return "clock"
        case .displays: return "display"
        case .keyboard: return "sun.max"
        case .volume: return "speaker.wave.2.fill"
        case .wifi: return "wifi"
        case .primaryBentoBox, .bentoBox: return "switch.2"
        case .screenMirroring: return "rectangle.on.rectangle"
        }
    }
}

/// Bar open/closed state used when folding section groups into one allow-list
/// (FancyTool-style: visible ∪ collapsible ∪ alwaysHidden; forcedHidden joins only
/// for `.everything`).
enum MenuBarSectionBarState: Equatable {
    case collapsed
    case expanded(showAlwaysHidden: Bool)
    /// Expanded with the always-hidden and the force-hidden sections both shown:
    /// the deepest reveal, taken from the always-hidden control.
    case everything
}

/// Whether one section is shown for the current bar state.
enum MenuBarSectionVisibility {
    static func isShown(_ section: MenuBarSection, bar: MenuBarSectionBarState) -> Bool {
        switch section {
        case .visible: return true
        case .hidden:
            if case .collapsed = bar { return false }
            return true
        case .alwaysHidden:
            switch bar {
            case .collapsed: return false
            case .expanded(let show): return show
            case .everything: return true
            }
        case .forcedHidden: return bar == .everything
        }
    }
}

/// Which system item tokens stay in the native allow-list for a bar state.
enum SystemItemAllowList {
    typealias BarState = MenuBarSectionBarState

    static func allowed(overrides: [Int: MenuBarSection],
                        bar: BarState,
                        universe: [Int] = MenuBarSystemModule.allCases.map(\.token)) -> [Int] {
        universe.filter { token in
            MenuBarSectionVisibility.isShown(overrides[token] ?? .visible, bar: bar)
        }
    }
}

/// App bundles allowed for a bar state, from a section map (pinned / remembered /
/// layout). Same fold as FancyTool; `.forcedHidden` joins only for `.everything`.
enum MenuBarSectionGroups {
    static func allowedBundles(sections: [String: MenuBarSection],
                               bar: MenuBarSectionBarState) -> [String] {
        sections.filter { MenuBarSectionVisibility.isShown($0.value, bar: bar) }
            .map(\.key)
            .sorted()
    }
}

// One status item another app owns. Apps' items expose no title or identifier
// on macOS 27, so the owning bundle and the frame are all there is. macOS's own
// extras do name themselves (com.apple.menuextra.focusmode...).
struct MenuBarInventoryItem: Equatable {
    let bundleIdentifier: String?
    let frame: CGRect
    // Set only for items of systemItemOwners.
    var systemIdentifier: String? = nil
    // The owner did not answer Accessibility in time, so the frame is unknown.
    var isUnreadable: Bool = false
    var ownerName: String? = nil
    // Run from outside an Applications folder (iStat Menus 7 runs its menu bar
    // from Application Support, #521) on a macOS that then hides it although
    // its bundle id is allowed. Set by the inventory only where that holds.
    var runsOutsideApplicationsFolder: Bool = false
}

// One connected display. Every display has its own menu bar, but AppKit hands
// over the arrow's frame on whichever display it is drawn on right now, while
// Accessibility may list the other apps' items on another one. AppKit frames
// start at the primary display's bottom-left, Accessibility frames at its
// top-left, so each display carries both.
struct MenuBarDisplay: Equatable {
    let appKitFrame: CGRect
    let accessibilityFrame: CGRect

    init(appKitFrame: CGRect, primaryDisplayHeight: CGFloat) {
        self.appKitFrame = appKitFrame
        accessibilityFrame = CGRect(x: appKitFrame.minX, y: primaryDisplayHeight - appKitFrame.maxY,
                                    width: appKitFrame.width, height: appKitFrame.height)
    }

    static func current() -> [MenuBarDisplay] {
        return displays(screenFrames: NSScreen.screens.map(\.frame))
    }

    // The primary display is the first screen. It is not always the topmost
    // one: a display arranged above it has a negative Accessibility y.
    static func displays(screenFrames: [CGRect]) -> [MenuBarDisplay] {
        guard let primary = screenFrames.first else { return [] }
        return screenFrames.map { MenuBarDisplay(appKitFrame: $0, primaryDisplayHeight: primary.height) }
    }

    static func containing(appKitFrame frame: CGRect, in displays: [MenuBarDisplay]) -> MenuBarDisplay? {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.appKitFrame.contains(point) }
    }

    static func containing(accessibilityFrame frame: CGRect, in displays: [MenuBarDisplay]) -> MenuBarDisplay? {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.accessibilityFrame.contains(point) }
    }

    /// Fingerprint of connected displays (geometry and scale). Changes when
    /// screens attach, detach, or move; inventory frames from an older layout epoch
    /// must not be merged into a new read without re-measuring or an agent rebuild.
    static func connectionFingerprint(screens: [NSScreen] = NSScreen.screens) -> String {
        screens.map { screen in
            let frame = screen.frame
            return String(format: "%.1f,%.1f,%.1f,%.1f,%.2f",
                          frame.minX, frame.minY, frame.width, frame.height, screen.backingScaleFactor)
        }.joined(separator: "|")
    }
}

protocol MenuBarInventoryProviding: AnyObject {
    var isAuthorized: Bool { get }
    func requestAuthorization()
    // Every other app's status items, delivered on the main queue. Only meaningful
    // while nothing is hidden: once a native visibility assertion is active,
    // hidden items report stale frames.
    func snapshot(completion: @escaping ([MenuBarInventoryItem]) -> Void)
    /// Walk only the listed bundle ids (plus system owners when implemented).
    /// Defaults to a full walk.
    func snapshot(onlyBundles: Set<String>, completion: @escaping ([MenuBarInventoryItem]) -> Void)
}

extension MenuBarInventoryProviding {
    func snapshot(onlyBundles: Set<String>, completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        snapshot(completion: completion)
    }
}

// The section each app was last read in, per bundle.
protocol MenuBarSectionMemory: AnyObject {
    var sections: [String: MenuBarSection] { get set }
}

final class InMemorySectionMemory: MenuBarSectionMemory {
    var sections: [String: MenuBarSection] = [:]
}

/// UserDefaults may store section raw values as Int or String (`defaults write`).
enum MenuBarSectionDefaultsCoding {
    static func appSections(from stored: [String: Any]?) -> [String: MenuBarSection] {
        guard let stored else { return [:] }
        var result: [String: MenuBarSection] = [:]
        for (key, value) in stored {
            guard let raw = intValue(value), let section = MenuBarSection(rawValue: raw) else { continue }
            result[key] = section
        }
        return result
    }

    static func systemSections(from stored: [String: Any]?) -> [Int: MenuBarSection] {
        guard let stored else { return [:] }
        var result: [Int: MenuBarSection] = [:]
        for (key, value) in stored {
            guard let token = Int(key), let raw = intValue(value),
                  let section = MenuBarSection(rawValue: raw) else { continue }
            result[token] = section
        }
        return result
    }

    private static func intValue(_ value: Any) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }
}

// Kept across launches of Hidden Bar, so login items that start after it
// return to the section they were in.
final class UserDefaultsSectionMemory: MenuBarSectionMemory {
    static let key = "nativeVisibilityLastSections"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var sections: [String: MenuBarSection] {
        get {
            MenuBarSectionDefaultsCoding.appSections(from: defaults.dictionary(forKey: Self.key))
        }
        set {
            defaults.set(newValue.mapValues(\.rawValue), forKey: Self.key)
        }
    }
}

// Pinned sections (beta, macOS 27 direct build): the section the user chose
// for each app, which macOS's placement of a new or relaunched icon no longer
// changes. Until it is first written it reads as the sections each app was
// last read in, so turning the beta on keeps every app where it was.
final class UserDefaultsPinnedSections: MenuBarSectionMemory {
    static let key = "pinnedSections"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var sections: [String: MenuBarSection] {
        get {
            guard let stored = defaults.dictionary(forKey: Self.key) else {
                return UserDefaultsSectionMemory(defaults: defaults).sections
            }
            return MenuBarSectionDefaultsCoding.appSections(from: stored)
        }
        set {
            defaults.set(newValue.mapValues(\.rawValue), forKey: Self.key)
        }
    }
}

protocol MenuBarSystemSectionMemory: AnyObject {
    var sections: [Int: MenuBarSection] { get set }
}

extension MenuBarSystemSectionMemory {
    func effectiveSection(for token: Int) -> MenuBarSection {
        if let explicit = sections[token] { return explicit }
        if token == MenuBarSystemModule.primaryBentoBox.token {
            return sections[MenuBarSystemModule.bentoBox.token] ?? .visible
        }
        if token == MenuBarSystemModule.bentoBox.token {
            return sections[MenuBarSystemModule.primaryBentoBox.token] ?? .visible
        }
        return .visible
    }

    /// Overrides for allow-list computation: every known module resolved, plus any extra tokens.
    var allowListOverrides: [Int: MenuBarSection] {
        var merged = Dictionary(uniqueKeysWithValues: MenuBarSystemModule.allCases.map {
            ($0.token, effectiveSection(for: $0.token))
        })
        for (token, section) in sections where merged[token] == nil {
            merged[token] = section
        }
        return merged
    }
}

final class InMemorySystemSections: MenuBarSystemSectionMemory {
    var sections: [Int: MenuBarSection] = [:]
}

/// Per-token section for system extras (Icons › System icons). Missing = visible.
final class UserDefaultsSystemSections: MenuBarSystemSectionMemory {
    static let key = "systemPinnedSections"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var sections: [Int: MenuBarSection] {
        get {
            MenuBarSectionDefaultsCoding.systemSections(from: defaults.dictionary(forKey: Self.key))
        }
        set {
            defaults.set(Dictionary(uniqueKeysWithValues: newValue.map { (String($0.key), $0.value.rawValue) }),
                         forKey: Self.key)
        }
    }
}

// Apps that recreate their status item without relaunching (BitBar, SwiftBar)
// read as dragged on every recreation; a bundle in this set keeps its pinned
// section whatever position is observed.
final class UserDefaultsDragLocks {
    static let key = "pinnedDragLocks"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var bundles: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.key) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.key) }
    }
}

// The apps the user placed on purpose: from Settings, a ⌘-drag, or an answer to
// the arrivals question. Those sections are intent, and no read may rewrite
// them. Every other pin follows the icon, because macOS puts an icon that
// appears again at the left end of the bar: the hidden side of the arrow, where
// a pin still calling it visible would leave it showing in the wrong zone.
protocol MenuBarPlacedMemory: AnyObject {
    var bundles: Set<String> { get set }
}

final class InMemoryPlacedSections: MenuBarPlacedMemory {
    var bundles: Set<String> = []
}

final class UserDefaultsPlacedSections: MenuBarPlacedMemory {
    static let key = "placedSections"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var bundles: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.key) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Self.key) }
    }
}

enum PinnedSectionResolver {
    // Where an app that starts with no pinned section goes.
    static let newAppSection: MenuBarSection = .visible

    // Turns one read of the bar into the sections to apply. First sighting of an
    // app fills the table (or `newAppSection` after a launch). Later position
    // changes do **not** rewrite a pin the user placed, and never rewrite one in
    // the always-hidden zone: macOS reflow when always-hidden icons show or hide
    // looked like a ⌘-drag and shoved apps into the wrong section. Every other
    // pin does follow the icon across the arrow, which is the boundary the user
    // drags and the one macOS re-inserts icons across.
    // Real ⌘-drags go through `PinnedDragMonitor` / `PinnedSectionEdits`.
    // `observed` still follows every read so relaunches can be told apart from
    // moves. `ignoringDrags` is kept for call-site compatibility; locks are
    // enforced by the drag monitor.
    static func resolve(read: [String: MenuBarSection],
                        launchedSinceRead: Set<String>,
                        ignoringDrags: Set<String> = [],
                        placedByUser: Set<String> = [],
                        acceptObservedMoves: Bool = true,
                        observed: inout [String: MenuBarSection],
                        table: inout [String: MenuBarSection]) -> [String: MenuBarSection] {
        var resolved: [String: MenuBarSection] = [:]
        for (bundle, position) in read {
            let launched = launchedSinceRead.contains(bundle)
            switch table[bundle] {
            case nil:
                // First sighting (or after Remove): take the read, unless this
                // launch just started — then prefer the default new-app section.
                // `ignoringDrags` is enforced by PinnedDragMonitor on ⌘-drag.
                table[bundle] = launched ? newAppSection : position
            case .some(let pinned):
                // A section the user chose is intent, so it stays. Anything else
                // follows the icon, but only across the arrow: the always-hidden
                // separator is read through a frame reused while it is tucked, so
                // a reflow around it is not a move.
                let acrossTheArrow = (pinned == .visible || pinned == .hidden)
                    && (position == .visible || position == .hidden)
                if !placedByUser.contains(bundle), acrossTheArrow, pinned != position,
                   acceptObservedMoves || observed[bundle] != position {
                    table[bundle] = position
                }
            }
            observed[bundle] = position
            resolved[bundle] = table[bundle]
        }
        return resolved
    }

    static func resetAllToVisible(_ table: [String: MenuBarSection]) -> [String: MenuBarSection] {
        return table.mapValues { _ in .visible }
    }
}

// Edits from Preferences (and the debug hooks). The engine applies them when
// the controller passes on `.pinnedSectionsChanged`.
enum PinnedSectionEdits {
    static func set(_ section: MenuBarSection, for bundle: String, in table: MenuBarSectionMemory,
                    placed: MenuBarPlacedMemory = UserDefaultsPlacedSections(),
                    byUser: Bool = true, repositions: Bool = false) {
        // Written by hand: Settings, a ⌘-drag, an answer to the arrivals question.
        // The read stops moving this app's section from now on.
        // A section the app itself defaulted to is not intent, so it stays
        // movable: `byUser` false leaves the mark alone.
        if byUser {
            var placedBundles = placed.bundles
            placedBundles.insert(bundle)
            placed.bundles = placedBundles
        }
        table.sections[bundle] = section
        if repositions { MenuBarPositionSync.reposition(bundle, to: section) }
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }

    /// One write + one notification after a control-item drag re-zones many apps.
    static func setMany(_ updates: [(section: MenuBarSection, bundle: String)],
                        in table: MenuBarSectionMemory,
                        placed: MenuBarPlacedMemory = UserDefaultsPlacedSections()) {
        guard !updates.isEmpty else { return }
        var next = table.sections
        var placedBundles = placed.bundles
        for update in updates {
            next[update.bundle] = update.section
            placedBundles.insert(update.bundle)
        }
        table.sections = next
        placed.bundles = placedBundles
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }

    /// Forgets which apps were placed by hand: "all visible" is no per-app intent.
    static func resetAllToVisible(in table: MenuBarSectionMemory,
                                  system: MenuBarSystemSectionMemory = UserDefaultsSystemSections(),
                                  placed: MenuBarPlacedMemory = UserDefaultsPlacedSections()) {
        table.sections = PinnedSectionResolver.resetAllToVisible(table.sections)
        system.sections = system.sections.mapValues { _ in .visible }
        placed.bundles = []
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }

    // Forgets an app that is gone: its section, its drag lock and the fact that
    // the user placed it. If it runs again it comes back as a new app
    // (`newAppSection`).
    static func remove(_ bundle: String, in table: MenuBarSectionMemory,
                       locks: UserDefaultsDragLocks = UserDefaultsDragLocks(),
                       placed: MenuBarPlacedMemory = UserDefaultsPlacedSections()) {
        table.sections.removeValue(forKey: bundle)
        locks.bundles.remove(bundle)
        var placedBundles = placed.bundles
        placedBundles.remove(bundle)
        placed.bundles = placedBundles
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }

    static func setSystem(_ section: MenuBarSection, for token: Int,
                          in table: MenuBarSystemSectionMemory = UserDefaultsSystemSections()) {
        var next = table.sections
        next[token] = section
        if token == MenuBarSystemModule.bentoBox.token || token == MenuBarSystemModule.primaryBentoBox.token {
            next[MenuBarSystemModule.bentoBox.token] = section
            next[MenuBarSystemModule.primaryBentoBox.token] = section
        }
        table.sections = next
        NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
    }
}

// The rows of the Preferences "Menu bar apps" list: every app the table
// knows, by name. `name` is nil for an app that is not installed any more.
enum PinnedSectionsList {
    struct Entry: Equatable {
        let bundle: String
        let name: String
        let section: MenuBarSection
        var ignoresDrags = false
        // Waiting for an answer in the arrivals inbox: listed first, tagged NEW.
        var isNew = false
    }

    static func entries(table: [String: MenuBarSection], name: (String) -> String?,
                        ignoringDrags: Set<String> = [], pending: Set<String> = []) -> [Entry] {
        return table.map { bundle, section in
            let label = bundle == MenuBarLayoutResolver.systemExtrasBundle ? "macOS extras (Focus, Now Playing...)" : (name(bundle) ?? bundle)
            return Entry(bundle: bundle, name: label, section: section, ignoresDrags: ignoringDrags.contains(bundle),
                         isNew: pending.contains(bundle))
        }.sorted {
            if $0.isNew != $1.isNew { return $0.isNew }
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.bundle < $1.bundle : order == .orderedAscending
        }
    }
}

extension Notification.Name {
    // Posted on the main queue after Preferences edited the pinned sections.
    static let pinnedSectionsChanged = Notification.Name("pinnedSectionsChanged")
}

struct MenuBarLayout: Equatable {
    // One section per owning bundle, because hiding is per bundle.
    var sections: [String: MenuBarSection]
    // Visible-section items whose owner has no bundle id. The allow-list cannot
    // name them, so any restriction would hide them.
    var unnameableVisibleItems: [String] = []
    // Visible-section system extras that no system item identifier covers. Only
    // their bundle can try to keep them, so the engine checks they stay shown.
    var unprovenVisibleSystemItems: [String] = []
    // Apps macOS will not keep although their bundle id is allowed, by bundle,
    // with the name Preferences shows. Kept whatever section they are in, as
    // pinned sections may move them after the read.
    var appsMacOSHides: [String: String] = [:]
    // The active display's menu bar overflowed (a narrow display), and macOS
    // lists only the items that fit, so apps are missing from `sections`.
    var isIncomplete = false

    // An incomplete read with the apps it missed taken from an earlier read.
    func fillingIn(from earlier: MenuBarLayout) -> MenuBarLayout {
        var layout = self
        layout.sections.merge(earlier.sections) { current, _ in current }
        layout.appsMacOSHides.merge(earlier.appsMacOSHides) { current, _ in current }
        return layout
    }

    func bundles(in wanted: Set<MenuBarSection>) -> [String] {
        return sections.filter { wanted.contains($0.value) }.map(\.key).sorted()
    }

    // Names of the visible-section apps macOS hides whatever the allow-list says.
    var unkeepableVisibleApps: [String] {
        return bundles(in: [.visible]).compactMap { appsMacOSHides[$0] }.sorted()
    }

    // Why nothing may be hidden with this layout: fail open rather than hide an
    // item the user put in the visible section. `names` are what the user would
    // recognise; empty when the items have none (no bundle id).
    func keepWholeBlocker(unkeepableSystemItems: Set<String>) -> (reason: String, names: [String])? {
        if !unnameableVisibleItems.isEmpty {
            return ("items right of the arrow have no bundle id, so macOS cannot be told to keep them: \(unnameableVisibleItems)", [])
        }
        let unkeepable = unprovenVisibleSystemItems.filter(unkeepableSystemItems.contains)
        if !unkeepable.isEmpty {
            return ("macOS hides these system items while hiding anything, and they sit right of the arrow: \(unkeepable)",
                    unkeepable.map(NativeVisibilityEngine.displayName(ofSystemItem:)))
        }
        if !unkeepableVisibleApps.isEmpty {
            return ("macOS hides these apps run from outside an Applications folder although they are allowed, and they sit right of the arrow: \(unkeepableVisibleApps)",
                    unkeepableVisibleApps)
        }
        return nil
    }

    func reasonToKeepBarWhole(unkeepableSystemItems: Set<String>) -> String? {
        return keepWholeBlocker(unkeepableSystemItems: unkeepableSystemItems)?.reason
    }

    // Apps sit right of the arrow and none left of it: a collapse hides nothing.
    var hasNothingToHide: Bool {
        return !bundles(in: [.visible]).isEmpty && bundles(in: [.hidden, .alwaysHidden]).isEmpty
    }

    /// Section map from MenuBarAgent numbers and the pinned table, without an
    /// Accessibility walk. Optional metadata comes from the last full read.
    static func fromPinsAndAgent(positions: [String: Double],
                                 pins: [String: MenuBarSection],
                                 rememberedUnkeepable: [String: String] = [:],
                                 prior: MenuBarLayout? = nil) -> MenuBarLayout {
        let sections = MenuBarPositionSync.roster(positions: positions, pins: pins)
        var layout = MenuBarLayout(sections: sections, appsMacOSHides: rememberedUnkeepable)
        if let prior {
            layout.unprovenVisibleSystemItems = prior.unprovenVisibleSystemItems
            layout.unnameableVisibleItems = prior.unnameableVisibleItems
        }
        return layout
    }
}

enum MenuBarLayoutResolver {
    // Bundles whose items are macOS's own controls protected by system item
    // identifiers (clock, Wi-Fi, Control Center...). They cannot be hidden by
    // bundle, so they are left out of the layout and kept visible separately.
    // SystemUIServer is not one of them: its legacy Menu Extras (Time
    // Machine...) carry no system item identifier and can only stay visible
    // through the per-bundle allow list, so they are sectioned by position like
    // any other app.
    static let systemItemOwners: Set<String> = ["com.apple.MenuBarAgent", "com.apple.controlcenter"]

    // The extras NativeVisibilityEngine.systemItemsToKeep covers. On 27.2 the
    // system item identifiers are battery, bluetooth, clock, displays, keyboard,
    // volume, wifi, primaryBentoBox (Control Center) and screenMirroring.
    static let extrasKeptBySystemItem: Set<String> = [
        "com.apple.menuextra.battery", "com.apple.menuextra.bluetooth", "com.apple.menuextra.clock",
        "com.apple.menuextra.display", "com.apple.menuextra.textinput", "com.apple.menuextra.sound",
        "com.apple.menuextra.wifi", "com.apple.menuextra.controlcenter", "com.apple.menuextra.screenmirroring",
    ]

    // Every other system extra (Focus, Now Playing, Siri, Stage Manager...) is
    // drawn by Control Center, so its bundle is the only name that can try to
    // keep them visible.
    static let systemExtrasBundle = "com.apple.controlcenter"

    // The chevron macOS 27 puts in a menu bar too narrow for every item.
    static let overflowIndicator = "menu-bar-overflow-indicator"

    static func resolve(inventory: [MenuBarInventoryItem],
                        separatorFrame: CGRect,
                        alwaysHiddenSeparatorFrame: CGRect?,
                        displays: [MenuBarDisplay] = [],
                        isLTR: Bool,
                        excludingBundle ownBundle: String?) -> MenuBarLayout {
        var layout = MenuBarLayout(sections: [:])
        // With no display list, or an arrow on none of them, every frame is
        // taken as being on the arrow's display, as on a single display.
        let arrowDisplay = MenuBarDisplay.containing(appKitFrame: separatorFrame, in: displays)
        for item in inventory {
            if let ownBundle = ownBundle, item.bundleIdentifier == ownBundle { continue }
            let section: MenuBarSection
            if item.isUnreadable {
                // Where an unreadable app's items sit is unknown: count them visible.
                section = .visible
            } else if let arrowDisplay = arrowDisplay {
                if let itemDisplay = MenuBarDisplay.containing(accessibilityFrame: item.frame, in: displays) {
                    section = self.section(of: item.frame,
                                           separatorFrame: projected(separatorFrame, from: arrowDisplay, to: itemDisplay, isLTR: isLTR),
                                           alwaysHiddenSeparatorFrame: alwaysHiddenSeparatorFrame.map {
                                               projected($0, from: arrowDisplay, to: itemDisplay, isLTR: isLTR)
                                           },
                                           isLTR: isLTR)
                } else {
                    // On no display (pushed off a narrow one, mid-reflow): its
                    // side is unknown, so it counts visible, like an unreadable one.
                    section = .visible
                }
            } else {
                section = self.section(of: item.frame,
                                       separatorFrame: separatorFrame,
                                       alwaysHiddenSeparatorFrame: alwaysHiddenSeparatorFrame,
                                       isLTR: isLTR)
            }
            guard var key = item.bundleIdentifier else {
                if section == .visible {
                    layout.unnameableVisibleItems.append("\(item.ownerName ?? "unknown owner") at x=\(Int(item.frame.midX))")
                }
                continue
            }
            if systemItemOwners.contains(key),
               item.systemIdentifier == overflowIndicator || item.systemIdentifier == "\(overflowIndicator)-expanded" {
                layout.isIncomplete = true
                continue
            }
            if systemItemOwners.contains(key) {
                // Unidentified ones are assumed covered by system item identifiers.
                guard let identifier = item.systemIdentifier,
                      !extrasKeptBySystemItem.contains(identifier) else { continue }
                if section == .visible {
                    layout.unprovenVisibleSystemItems.append(identifier)
                }
                key = systemExtrasBundle
            } else if item.runsOutsideApplicationsFolder {
                layout.appsMacOSHides[key] = item.ownerName ?? key
            }
            // One app can own several items, but hiding applies to the whole
            // bundle. The most visible item wins so an icon the user kept visible
            // is never hidden because a sibling sits in the hidden section.
            layout.sections[key] = min(layout.sections[key] ?? section, section)
        }
        return layout
    }

    // Status items line up from the arrow's edge of each display (the right
    // edge left to right), so the same item keeps its distance from that edge
    // on every display. Moves a separator frame from the display AppKit drew it
    // on to the one an item was listed on, keeping that distance.
    static func projected(_ frame: CGRect, from source: MenuBarDisplay, to target: MenuBarDisplay, isLTR: Bool) -> CGRect {
        guard source != target else { return frame }
        let dx = isLTR ? target.appKitFrame.maxX - source.appKitFrame.maxX
                       : target.appKitFrame.minX - source.appKitFrame.minX
        return frame.offsetBy(dx: dx, dy: 0)
    }

    // Read with no always-hidden boundary, every app left of the arrow is hidden.
    // An app last read always hidden keeps that section: only a read with a
    // boundary can move an app between hidden and always hidden.
    static func keepingAlwaysHidden(_ read: [String: MenuBarSection],
                                    remembered: [String: MenuBarSection]) -> [String: MenuBarSection] {
        var kept = read
        for (bundle, section) in read where section == .hidden && remembered[bundle] == .alwaysHidden {
            kept[bundle] = .alwaysHidden
        }
        return kept
    }

    // Hidden system extras drop out of Accessibility, unlike apps' items. With
    // no system extra listed at all (the clock always is), Accessibility is not
    // answering, for one while the screen is locked: nothing counts as missing.
    static func missingSystemItems(_ expected: [String], in inventory: [MenuBarInventoryItem]) -> [String] {
        let present = Set(inventory.compactMap(\.systemIdentifier))
        guard !present.isEmpty else { return [] }
        return expected.filter { !present.contains($0) }
    }

    static func section(of frame: CGRect,
                        separatorFrame: CGRect,
                        alwaysHiddenSeparatorFrame: CGRect?,
                        isLTR: Bool) -> MenuBarSection {
        // Distance toward the arrow side: positive means on the visible side.
        func towardArrow(_ x: CGFloat, from boundary: CGRect) -> CGFloat {
            return isLTR ? x - boundary.midX : boundary.midX - x
        }
        if towardArrow(frame.midX, from: separatorFrame) > 0 {
            return .visible
        }
        if let alwaysHidden = alwaysHiddenSeparatorFrame,
           towardArrow(frame.midX, from: alwaysHidden) < 0 {
            return .alwaysHidden
        }
        return .hidden
    }
}

/// Pure rules for applying a ⌘-drag drop to the pinned-sections table.
enum PinnedDragApply {
    static func hitBundle(at point: CGPoint, in items: [MenuBarInventoryItem],
                          excluding ownBundle: String?) -> String? {
        let hits = items.filter { item in
            guard let bundle = item.bundleIdentifier, bundle != ownBundle, !item.isUnreadable else { return false }
            return item.frame.contains(point)
        }
        return hits.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })?
            .bundleIdentifier
    }

    static func section(of frame: CGRect, arrow: CGRect, alwaysHidden: CGRect?, isLTR: Bool) -> MenuBarSection {
        MenuBarLayoutResolver.section(of: frame, separatorFrame: arrow,
                                      alwaysHiddenSeparatorFrame: alwaysHidden, isLTR: isLTR)
    }

    static func shouldApply(bundle: String, newSection: MenuBarSection, current: MenuBarSection?,
                            ignoringDrags: Set<String>) -> Bool {
        if MenuBarLayoutResolver.systemItemOwners.contains(bundle) { return false }
        if ignoringDrags.contains(bundle) { return false }
        if current == .forcedHidden { return false }
        if newSection == .forcedHidden { return false }
        return current != newSection
    }

    /// ⌘-drag started on Hidden Bar's arrow / always-hidden separator (AppKit frames).
    static func isControlDrag(startBundle: String?, ownBundle: String?,
                              startPoint: CGPoint, arrow: CGRect?, alwaysHidden: CGRect?) -> Bool {
        if let startBundle, let ownBundle, startBundle == ownBundle { return true }
        let pad: CGFloat = 6
        if let arrow, arrow.insetBy(dx: -pad, dy: -pad).contains(startPoint) { return true }
        if let alwaysHidden, alwaysHidden.insetBy(dx: -pad, dy: -pad).contains(startPoint) { return true }
        return false
    }

    /// After the separators move, re-zone every readable inventory item by the new boundaries.
    /// A MenuBarAgent number wins over the picture: a hidden icon's frame stays
    /// where it was, and the number is where the drop landed.
    static func updatesAfterBoundaryMove(
        items: [MenuBarInventoryItem],
        arrow: CGRect,
        alwaysHidden: CGRect?,
        isLTR: Bool,
        excluding ownBundle: String?,
        currentSection: (String) -> MenuBarSection?,
        ignoringDrags: Set<String>,
        positions: [String: Double] = [:],
        arrowPosition: Double? = nil,
        separatorPosition: Double? = nil
    ) -> [(bundle: String, section: MenuBarSection)] {
        var frames: [String: CGRect] = [:]
        for item in items {
            guard let bundle = item.bundleIdentifier, bundle != ownBundle, !item.isUnreadable else { continue }
            if let existing = frames[bundle] {
                if item.frame.width * item.frame.height > existing.width * existing.height {
                    frames[bundle] = item.frame
                }
            } else {
                frames[bundle] = item.frame
            }
        }
        var bundles = Set(frames.keys)
        if arrowPosition != nil { bundles.formUnion(positions.keys) }
        var updates: [(bundle: String, section: MenuBarSection)] = []
        for bundle in bundles {
            let current = currentSection(bundle)
            let newSection: MenuBarSection
            if let arrowPosition, let position = positions[bundle] {
                newSection = MenuBarPositionSync.section(of: position, arrow: arrowPosition,
                                                         separator: separatorPosition)
            } else if let frame = frames[bundle] {
                // No number for this icon. Its frame is stale while it stays
                // hidden, so do not demote an always-hidden pin from it.
                if current == .alwaysHidden { continue }
                newSection = section(of: frame, arrow: arrow, alwaysHidden: alwaysHidden, isLTR: isLTR)
            } else {
                continue
            }
            guard shouldApply(bundle: bundle, newSection: newSection, current: current,
                              ignoringDrags: ignoringDrags) else { continue }
            updates.append((bundle, newSection))
        }
        return updates.sorted { $0.bundle < $1.bundle }
    }
}

/// MenuBarAgent's order. `TrailingItemPreferredPositions` is a distance from the
/// trailing edge: a smaller number sits closer to the clock. A reflow after
/// hiding reports Accessibility frames in a different order, so a section read
/// uses these numbers.
struct MenuBarTrailingPositions: Equatable {
    var values: [String: Double]

    static let positionsKey = "TrailingItemPreferredPositions"
    static let storeURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist")

    /// MenuBarAgent reads the absolute path of its group-container plist as a
    /// cfprefsd domain. That cache wins over a file that was written directly.
    static func loadAgent(from url: URL = storeURL) -> MenuBarTrailingPositions? {
        if let raw = CFPreferencesCopyAppValue(positionsKey as CFString, url.path as CFString) as? [String: Any],
           let cached = parsed(raw) {
            return cached
        }
        return load(from: url)
    }

    static func load(from url: URL = storeURL) -> MenuBarTrailingPositions? {
        guard let data = try? Data(contentsOf: url),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let raw = root[positionsKey] as? [String: Any] else { return nil }
        return parsed(raw)
    }

    private static func parsed(_ raw: [String: Any]) -> MenuBarTrailingPositions? {
        var values: [String: Double] = [:]
        for (key, value) in raw {
            if let number = value as? NSNumber {
                values[key] = number.doubleValue
            }
        }
        return values.isEmpty ? nil : MenuBarTrailingPositions(values: values)
    }

    func position(bundle: String, autosave: String) -> Double? {
        values["status:\(bundle)::\(autosave)"]
    }

    /// Several icons share a bundle. The one closest to the clock decides the
    /// section, matching the layout rule that the most visible item wins.
    func mostVisiblePosition(bundle: String) -> Double? {
        let prefix = "status:\(bundle)::"
        return values.compactMap { key, value in key.hasPrefix(prefix) ? value : nil }.min()
    }

    /// X grows toward the clock, so the existing left/right section test applies.
    func replacingFrames(in inventory: [MenuBarInventoryItem]) -> [MenuBarInventoryItem] {
        inventory.map { item in
            guard let bundle = item.bundleIdentifier, let position = mostVisiblePosition(bundle: bundle) else {
                return item
            }
            return MenuBarInventoryItem(bundleIdentifier: bundle,
                                        frame: CGRect(x: -position, y: 0, width: 1, height: 1),
                                        systemIdentifier: item.systemIdentifier,
                                        ownerName: item.ownerName,
                                        runsOutsideApplicationsFolder: item.runsOutsideApplicationsFolder)
        }
    }

    /// Publish through cfprefsd. `Data.write` updates the file and leaves the
    /// cache MenuBarAgent is reading on the old numbers.
    /// Writes only keys whose values differ from the on-disk agent table.
    static func writeAgentUpdates(_ updates: [String: Double], to url: URL = storeURL) throws {
        guard !updates.isEmpty else { return }
        let baseline = load(from: url)?.values ?? loadAgent(from: url)?.values ?? [:]
        var merged = baseline
        var touched = false
        for (key, value) in updates where merged[key] != value {
            merged[key] = value
            touched = true
        }
        guard touched else { return }
        try MenuBarTrailingPositions(values: merged).write(to: url)
    }

    func write(to url: URL) throws {
        if let onDisk = Self.load(from: url), onDisk.values == values { return }
        MenuBarAgentWriteGuard.noteHiddenBarWroteMenuBarAgent()
        let domain = url.path as CFString
        let key = Self.positionsKey as CFString
        if let data = try? Data(contentsOf: url),
           let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            for (name, value) in root where name != Self.positionsKey {
                CFPreferencesSetAppValue(name as CFString, value as CFPropertyList, domain)
            }
        }
        CFPreferencesSetAppValue(key, values.mapValues { NSNumber(value: $0) } as CFDictionary, domain)
        guard CFPreferencesAppSynchronize(domain) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

/// Hidden Bar's copy of MenuBarAgent's numbers, and the rules for who wins.
/// An empty store takes the agent's table. A launch writes the saved table
/// over the agent. After that the saved numbers stay: a drift is written
/// back, a drag or a section change updates the saved numbers first.
enum MenuBarPositionSync {
    static let arrowKey = "status:com.dwarvesv.minimalbar::hiddenbar_expandcollapse"
    static let separatorKey = "status:com.dwarvesv.minimalbar::hiddenbar_terminate"

    struct Result: Equatable {
        var store: [String: Double]
        var agent: [String: Double]
    }

    static func launch(store: [String: Double], agent: [String: Double],
                       sections: [String: MenuBarSection] = [:]) -> Result {
        guard !store.isEmpty else { return Result(store: agent, agent: agent) }
        var result = merge(store: store, agent: agent, storeWinsKnownKeys: true, sections: sections)
        placeControls(on: &result, sections: sections)
        return result
    }

    static func pull(store: [String: Double], agent: [String: Double],
                     sections: [String: MenuBarSection] = [:],
                     pinnedBundles: Set<String> = []) -> Result {
        // After launch the saved numbers stay. MenuBarAgent moving an icon on
        // its own is written back. A drag or a section change updates the store
        // first, so this keeps that new place.
        var result = merge(store: store, agent: agent, storeWinsKnownKeys: true,
                           onlyKeysTheAgentHas: true, sections: sections)
        if !pinnedBundles.isEmpty {
            result.store = pruneStore(result.store, agent: result.agent, pinnedBundles: pinnedBundles,
                                      catalogFirstSeen: catalogFirstSeen())
        }
        return result
    }

    /// The file and the cache can disagree while a drop is landing. Prefer
    /// whichever one has actually moved away from the saved numbers.
    static func agentAfterDrag(store: [String: Double], file: [String: Double]?,
                               cache: [String: Double]?) -> [String: Double]? {
        if let file, !draggedKeys(store: store, agent: file).isEmpty { return file }
        if let cache, !draggedKeys(store: store, agent: cache).isEmpty { return cache }
        return file ?? cache
    }

    static func pointerMoved(from start: CGPoint, to end: CGPoint) -> Bool {
        let dx = end.x - start.x
        let dy = end.y - start.y
        return dx * dx + dy * dy > 1
    }

    /// Icons whose saved numbers differ from MenuBarAgent. That difference is
    /// the drag. Numbers MenuBarAgent left alone are not.
    static func draggedKeys(store: [String: Double], agent: [String: Double]) -> Set<String> {
        Set(store.keys.filter { agent[$0] != nil && store[$0] != agent[$0] })
    }

    /// False when MenuBarAgent already matches the saved numbers and there is
    /// no new icon to slot beside the arrow.
    static func needsPull(store: [String: Double], agent: [String: Double]) -> Bool {
        guard !store.isEmpty else { return true }
        if agent.keys.contains(where: { isPlaceableIcon($0) && store[$0] == nil }) { return true }
        return store.contains { key, value in
            guard let current = agent[key] else { return false }
            return current != value
        }
    }

    /// Stable hash of MenuBarAgent's position table for skipping redundant pulls.
    static func agentFingerprint(_ agent: [String: Double]) -> UInt64 {
        var hasher = Hasher()
        for key in agent.keys.sorted() {
            hasher.combine(key)
            hasher.combine(agent[key]!)
        }
        return UInt64(bitPattern: Int64(hasher.finalize()))
    }

    /// Drops saved numbers for icons MenuBarAgent no longer lists, unless the
    /// bundle is pinned (its section must survive a temporary absence).
    static func pruneColdStore(_ store: [String: Double], agent: [String: Double],
                               pinnedBundles: Set<String>) -> [String: Double] {
        pruneStore(store, agent: agent, pinnedBundles: pinnedBundles, catalogFirstSeen: [:])
    }

    /// Thirty-day grace for cataloged apps that left the bar before dropping
    /// their saved numbers. Unpinned keys with no catalog entry go immediately.
    static let storeRetention: TimeInterval = 30 * 24 * 3600

    static func catalogFirstSeen(from defaults: UserDefaults = AppDefaults.store) -> [String: Date] {
        guard let raw = defaults.dictionary(forKey: "menuBarCatalogFirstSeen") as? [String: Double] else {
            return [:]
        }
        return raw.mapValues { Date(timeIntervalSince1970: $0) }
    }

    static func pruneStore(_ store: [String: Double], agent: [String: Double],
                           pinnedBundles: Set<String>,
                           catalogFirstSeen: [String: Date],
                           now: Date = Date()) -> [String: Double] {
        var next = store
        for key in store.keys {
            guard isPlaceableIcon(key), agent[key] == nil else { continue }
            guard let bundle = appBundle(of: key), !pinnedBundles.contains(bundle) else { continue }
            if let seen = catalogFirstSeen[bundle],
               now.timeIntervalSince(seen) < storeRetention {
                continue
            }
            next.removeValue(forKey: key)
        }
        return next
    }

    static func agentUpdates(desired: [String: Double], current: [String: Double]) -> [String: Double] {
        desired.filter { current[$0.key] != $0.value }
    }

    /// The hidden control stays on its saved number. MenuBarAgent moves it
    /// while another icon is dragged; that move is not part of the drag.
    static func keysKeptFromDrag(_ keys: Set<String>) -> Set<String> {
        keys.filter { $0 != arrowKey }
    }

    /// Applies a drag's new numbers. `keys` comes from `draggedKeys`.
    static func keepingDragged(_ store: [String: Double], agent: [String: Double],
                               keys: Set<String>) -> [String: Double] {
        var next = store
        for key in keys {
            if let value = agent[key] { next[key] = value }
        }
        return next
    }

    /// The spot a section setting gives one app: clock side of the arrow when
    /// shown, just past the arrow when hidden, just past the separator when
    /// always hidden.
    static func placing(_ section: MenuBarSection, of bundle: String,
                        store: [String: Double], agent: [String: Double]) -> Result {
        let keys = (Set(store.keys).union(agent.keys)).filter { appBundle(of: $0) == bundle }.sorted()
        guard !keys.isEmpty, let arrow = store[arrowKey] ?? agent[arrowKey] else {
            return Result(store: store, agent: agent)
        }
        let separator = store[separatorKey] ?? agent[separatorKey]
        var placed = store.filter { !keys.contains($0.key) }.map(\.value)
        placed.append(contentsOf: agent.filter { !keys.contains($0.key) }.map(\.value))
        var nextStore = store
        var nextAgent = agent
        for key in keys {
            let slot: Double
            switch section {
            case .visible:
                slot = slotRightOfArrow(arrow: arrow, positions: placed)
            case .hidden:
                slot = slotPast(arrow, positions: placed)
            case .alwaysHidden, .forcedHidden:
                slot = slotPast(separator ?? arrow, positions: placed)
            }
            nextStore[key] = slot
            if nextAgent[key] != nil { nextAgent[key] = slot }
            placed.append(slot)
        }
        return Result(store: nextStore, agent: nextAgent)
    }

    /// True from mouse-down to mouse-up of a menu-bar drag, so a pull does not
    /// write the saved numbers back over the icon the user is moving.
    static var userIsDragging = false

    /// MenuBarAgent often records the drop after the mouse goes up.
    /// Until this instant, a plist change is the drop and is kept.
    static var acceptDragUntil: TimeInterval = 0

    /// The order file changed while the mouse was still down.
    static var dragTouchedFile = false

    static func noteDragEnded(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        acceptDragUntil = now + 5
    }

    static func stillAcceptingDrag(until: TimeInterval,
                                   now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> Bool {
        until > now
    }

    /// Saves every icon whose MenuBarAgent number changed, then writes the
    /// others back. The hidden control is one of the others: its saved number
    /// is written back. `changed` is false when nothing has moved yet.
    /// The bundle is the one app that moved, when there is exactly one.
    static func keepDraggedPositions() -> (bundle: String?, changed: Bool) {
        guard AppDefaults.allowsHostSideEffects else { return (nil, false) }
        let defaults = UserDefaultsMenuBarPositions()
        let file = MenuBarTrailingPositions.load()?.values
        let cache = MenuBarTrailingPositions.loadAgent()?.values
        guard let agent = agentAfterDrag(store: defaults.values, file: file, cache: cache) else {
            return (nil, false)
        }
        let moved = draggedKeys(store: defaults.values, agent: agent)
        let keys = keysKeptFromDrag(moved)
        guard !moved.isEmpty else { return (nil, false) }
        let pins = UserDefaultsPinnedSections().sections
        var store = keepingDragged(defaults.values, agent: agent, keys: keys)
        store = pruneStore(store, agent: agent, pinnedBundles: Set(pins.keys),
                           catalogFirstSeen: catalogFirstSeen())
        defaults.values = store
        let restored = pull(store: store, agent: agent, pinnedBundles: Set(pins.keys)).agent
        let updates = agentUpdates(desired: restored, current: agent)
        if !updates.isEmpty {
            try? MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
        }
        if !keys.isEmpty {
            AppLog.publicLine("MenuBarOrder: kept the icons the drag moved")
        }
        let bundles = Set(keys.compactMap { appBundle(of: $0) })
        return (bundles.count == 1 ? bundles.first : nil, true)
    }

    static func reposition(_ bundle: String, to section: MenuBarSection) {
        guard AppDefaults.allowsHostSideEffects,
              let agent = MenuBarTrailingPositions.loadAgent()?.values else { return }
        let defaults = UserDefaultsMenuBarPositions()
        guard !defaults.values.isEmpty else { return }
        let result = placing(section, of: bundle, store: defaults.values, agent: agent)
        defaults.values = result.store
        let updates = agentUpdates(desired: result.agent, current: agent)
        guard !updates.isEmpty else { return }
        try? MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
    }

    /// Halfway from the arrow toward the nearest icon on the clock side.
    /// With nothing there yet, one icon-width closer to the clock.
    static func slotRightOfArrow(arrow: Double, positions: [Double]) -> Double {
        let closerToClock = positions.filter { $0 < arrow - 0.5 }
        guard let nearest = closerToClock.max() else { return arrow - 32 }
        return nearest + (arrow - nearest) / 2
    }

    private static func isPlaceableIcon(_ key: String) -> Bool {
        key.hasPrefix("status:")
            && !key.hasSuffix("::hiddenbar_expandcollapse")
            && !key.hasSuffix("::hiddenbar_terminate")
    }

    private static func merge(store: [String: Double], agent: [String: Double],
                              storeWinsKnownKeys: Bool,
                              onlyKeysTheAgentHas: Bool = false,
                              sections: [String: MenuBarSection]) -> Result {
        var nextAgent = agent
        var nextStore = store
        if storeWinsKnownKeys {
            for (key, value) in store where !onlyKeysTheAgentHas || agent[key] != nil {
                nextAgent[key] = value
            }
        } else {
            for (key, value) in agent where store[key] != nil { nextStore[key] = value }
        }
        let arrow = nextAgent[arrowKey] ?? nextStore[arrowKey]
        let newKeys = agent.keys.filter { isPlaceableIcon($0) && store[$0] == nil }.sorted()
        var placed = Array(nextAgent.values)
        for key in newKeys {
            if let bundle = appBundle(of: key), let section = sections[bundle], section != .visible {
                continue
            }
            let value = arrow.map { slotRightOfArrow(arrow: $0, positions: placed) } ?? agent[key] ?? 0
            nextAgent[key] = value
            nextStore[key] = value
            placed.append(value)
        }
        for (key, value) in nextAgent where nextStore[key] == nil {
            nextStore[key] = value
        }
        return Result(store: nextStore, agent: nextAgent)
    }

    /// The control is the clock-side edge of its section. When a pinned icon
    /// sits further toward the clock, move the control into the gap just
    /// clock-side of that icon. Shown icons that would fall onto the hidden
    /// side are put back just clock-side of the arrow.
    private static func placeControls(on result: inout Result, sections: [String: MenuBarSection]) {
        guard !sections.isEmpty else { return }
        // An always-hidden icon parked on the clock side of the arrow is not
        // that section's right edge. Put it back past the separator first, or
        // the separator would be dragged into the visible row.
        restore(sections: [.alwaysHidden, .forcedHidden], past: separatorKey, on: &result, pins: sections)
        if let slot = rightEdgeSlot(for: .hidden, control: arrowKey, in: result.agent, sections: sections) {
            result.agent[arrowKey] = slot
            result.store[arrowKey] = slot
        }
        if let slot = rightEdgeSlot(for: .alwaysHidden, control: separatorKey, in: result.agent, sections: sections) {
            result.agent[separatorKey] = slot
            result.store[separatorKey] = slot
        }
        keepShownIconsOnTheClockSide(of: &result, sections: sections)
    }

    /// Clock-side of the arrow, but pinned past `control`. Move each one just
    /// beyond that control, closest to the arrow first.
    private static func restore(sections wanted: [MenuBarSection], past control: String,
                                on result: inout Result, pins: [String: MenuBarSection]) {
        guard let arrow = result.agent[arrowKey], let edge = result.agent[control] else { return }
        let misplaced = result.agent.filter { key, value in
            guard value < arrow - 0.001, let bundle = appBundle(of: key),
                  let section = pins[bundle], wanted.contains(section) else { return false }
            return true
        }.sorted { $0.value > $1.value }
        var placed = Array(result.agent.values)
        for (key, _) in misplaced {
            let slot = slotPast(edge, positions: placed)
            result.agent[key] = slot
            result.store[key] = slot
            placed.append(slot)
        }
    }

    /// Halfway from `edge` toward the nearest icon further from the clock.
    private static func slotPast(_ edge: Double, positions: [Double]) -> Double {
        let further = positions.filter { $0 > edge + 0.5 }
        guard let nearest = further.min() else { return edge + 32 }
        return edge + (nearest - edge) / 2
    }

    /// An icon with no pin, or an explicit visible pin, belongs on the clock
    /// side of the arrow. Moving the arrow must not leave it in the hidden section.
    private static func keepShownIconsOnTheClockSide(of result: inout Result,
                                                     sections: [String: MenuBarSection]) {
        guard let arrow = result.agent[arrowKey] else { return }
        var shared: [Double: Int] = [:]
        for value in result.agent.values { shared[value, default: 0] += 1 }
        let misplaced = result.agent.filter { key, value in
            // Several icons on one number were parked there together, not placed.
            guard shared[value] == 1 else { return false }
            guard value > arrow + 0.001, let bundle = appBundle(of: key) else { return false }
            let section = sections[bundle]
            return section == nil || section == .visible
        }.sorted { $0.value < $1.value }
        var placed = Array(result.agent.values)
        for (key, _) in misplaced {
            let slot = slotRightOfArrow(arrow: result.agent[arrowKey] ?? arrow, positions: placed)
            result.agent[key] = slot
            result.store[key] = slot
            placed.append(slot)
        }
    }

    private static func rightEdgeSlot(for section: MenuBarSection, control: String,
                                      in positions: [String: Double],
                                      sections: [String: MenuBarSection]) -> Double? {
        guard let current = positions[control] else { return nil }
        let members = positions.compactMap { key, value -> Double? in
            guard let bundle = appBundle(of: key), sections[bundle] == section else { return nil }
            return value
        }
        guard let rightmost = members.min(), rightmost < current - 0.001 else { return nil }
        let towardClock = positions.compactMap { key, value -> Double? in
            guard key != control, value < rightmost - 0.001 else { return nil }
            return value
        }
        if let nearest = towardClock.max() {
            return nearest + (rightmost - nearest) / 2
        }
        return rightmost - 1
    }

    static func statusBundles(in positions: [String: Double]) -> Set<String> {
        Set(positions.keys.compactMap { appBundle(of: $0) })
    }

    /// Every status item MenuBarAgent lists, plus the pins already stored.
    /// A pin wins. An icon with no pin takes the section its position falls in.
    /// Several items of one app: the one closest to the clock decides.
    /// `onlyBundles` limits which unpinned icons are adopted. A new icon is
    /// left out until it has been moved beside the arrow, so the spot
    /// MenuBarAgent dropped it on is not recorded as its section.
    static func roster(positions: [String: Double], pins: [String: MenuBarSection],
                       onlyBundles: Set<String>? = nil) -> [String: MenuBarSection] {
        let arrow = positions[arrowKey]
        let separator = positions[separatorKey]
        var closest: [String: Double] = [:]
        for (key, value) in positions {
            guard let bundle = appBundle(of: key) else { continue }
            if let known = closest[bundle], known <= value { continue }
            closest[bundle] = value
        }
        var merged = pins
        for (bundle, value) in closest where merged[bundle] == nil {
            if let onlyBundles, !onlyBundles.contains(bundle) { continue }
            merged[bundle] = section(of: value, arrow: arrow, separator: separator)
        }
        return merged
    }

    /// Clock side of the arrow is visible. Past the always-hidden separator is
    /// always hidden. Between the two is hidden. With no arrow, visible.
    static func section(of position: Double, arrow: Double?, separator: Double?) -> MenuBarSection {
        if let arrow, position < arrow { return .visible }
        if let separator, position > separator { return .alwaysHidden }
        return arrow == nil ? .visible : .hidden
    }

    private static func appBundle(of key: String) -> String? {
        guard key.hasPrefix("status:") else { return nil }
        let body = key.dropFirst("status:".count)
        guard let split = body.range(of: "::") else { return nil }
        let bundle = String(body[..<split.lowerBound])
        if bundle.isEmpty || bundle == "com.dwarvesv.minimalbar" || bundle == "Hidden Bar" { return nil }
        return bundle
    }
}

final class UserDefaultsMenuBarPositions {
    static let key = "menuBarPositions"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    var values: [String: Double] {
        get {
            guard let stored = defaults.dictionary(forKey: Self.key) else { return [:] }
            var result: [String: Double] = [:]
            for (key, value) in stored {
                if let number = value as? NSNumber { result[key] = number.doubleValue }
            }
            return result
        }
        set { defaults.set(newValue, forKey: Self.key) }
    }
}

/// Copies the position table. MenuBarAgent is left running: unloading it
/// removes other apps' status items.
enum MenuBarAgentOrder {
    static func applyAtLaunch(then completion: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let defaults = UserDefaultsMenuBarPositions()
            let url = MenuBarTrailingPositions.storeURL
            // The cache, not the file. The hide started by the completion
            // re-activates the visibility assertion, and that is when
            // MenuBarAgent reads these numbers.
            let agent = MenuBarTrailingPositions.loadAgent(from: url)?.values ?? [:]
            let seeded = defaults.values.isEmpty
            let known = MenuBarPositionSync.statusBundles(in: defaults.values)
            let sections = Self.adoptRoster(from: agent, onlyBundles: seeded ? nil : known)
            let pinnedBundles = Set(UserDefaultsPinnedSections().sections.keys)
            var result = MenuBarPositionSync.launch(store: defaults.values, agent: agent, sections: sections)
            if !defaults.values.isEmpty {
                result.store = MenuBarPositionSync.pruneStore(result.store, agent: result.agent,
                                                              pinnedBundles: pinnedBundles,
                                                              catalogFirstSeen: MenuBarPositionSync.catalogFirstSeen())
            }
            defaults.values = result.store
            // Do not reload MenuBarAgent. Unloading it drops every other app's
            // status item, and most of them do not come back until that app
            // is opened again.
            let updates = MenuBarPositionSync.agentUpdates(desired: result.agent, current: agent)
            if !updates.isEmpty {
                backup(url)
                try? MenuBarTrailingPositions.writeAgentUpdates(updates, to: url)
            }
            if !seeded {
                // The new icon now sits just right of the arrow, so its section
                // is read from there instead of from where it was dropped.
                _ = Self.adoptRoster(from: result.agent)
            }
            if seeded {
                AppLog.publicLine("MenuBarOrder: seeded positions from MenuBarAgent")
            } else {
                AppLog.publicLine("MenuBarOrder: wrote saved positions to MenuBarAgent")
            }
            DispatchQueue.main.async(execute: completion)
        }
    }

    /// Pins MenuBarAgent already implies, without marking them as placed by hand.
    /// `onlyBundles` skips icons that have no saved position yet.
    fileprivate static func adoptRoster(from positions: [String: Double],
                                        onlyBundles: Set<String>? = nil) -> [String: MenuBarSection] {
        let pins = UserDefaultsPinnedSections()
        let next = MenuBarPositionSync.roster(positions: positions, pins: pins.sections,
                                              onlyBundles: onlyBundles)
        guard next != pins.sections else { return next }
        pins.sections = next
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
        }
        return next
    }

    private static func backup(_ url: URL) {
        let dest = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/HiddenBar-backup/menubar-\(Int(Date().timeIntervalSince1970)).plist")
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.copyItem(at: url, to: dest)
    }

}

/// Hidden Bar's own MenuBarAgent writes re-enter the vnode watch; ignore them
/// for a beat so pull does not run a full sync on its own echo.
enum MenuBarAgentWriteGuard {
    private static let lock = NSLock()
    private static var ignoreUntil: TimeInterval = 0

    static func noteHiddenBarWroteMenuBarAgent(deadline: TimeInterval = 0.35,
                                               now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        lock.lock()
        ignoreUntil = max(ignoreUntil, now + deadline)
        lock.unlock()
    }

    static func ignoresFileEvent(now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return ignoreUntil > now
    }

    #if DEBUG
    // Lets unit tests start from a clean deadline when another test just wrote.
    static func resetIgnoreDeadlineForTests() {
        lock.lock()
        ignoreUntil = 0
        lock.unlock()
    }
    #endif
}

/// After launch, the saved numbers are the positions. A plist change is
/// written back unless the user is dragging; a section change or a finished
/// drag updates the saved numbers first.
/// A vnode watch on its plist: cfprefsd replaces the file, so a deleted
/// inode is reopened. ponytail: no parent-directory watch; the plist is
/// already there.
final class MenuBarPositionWatch {
    private var source: DispatchSourceFileSystemObject?
    private var scheduledPull: DispatchWorkItem?
    private let queue = DispatchQueue(label: "menubar-position-watch")
    private let url: URL
    private let onPlaced: () -> Void
    /// Coalesce bursts from MenuBarAgent / cfprefsd into one pull.
    private let pullDebounce: TimeInterval = 0.08
    /// Last agent table that matched the store without a pull (file-only check).
    private var lastSkippedAgentFingerprint: UInt64?

    init(url: URL = MenuBarTrailingPositions.storeURL, onPlaced: @escaping () -> Void = {}) {
        self.url = url
        self.onPlaced = onPlaced
        queue.sync { self.arm() }
    }

    deinit {
        scheduledPull?.cancel()
        source?.cancel()
    }

    private func arm() {
        source?.cancel()
        source = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete, .revoke],
            queue: queue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let replaced = source.data.intersection([.rename, .delete, .revoke]).isEmpty == false
            self.schedulePull()
            if replaced { self.arm() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    private func schedulePull() {
        scheduledPull?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scheduledPull = nil
            self.pull()
        }
        scheduledPull = work
        queue.asyncAfter(deadline: .now() + pullDebounce, execute: work)
    }

    private func pull() {
        if MenuBarAgentWriteGuard.ignoresFileEvent() { return }
        if MenuBarPositionSync.userIsDragging {
            MenuBarPositionSync.dragTouchedFile = true
            return
        }
        if MenuBarPositionSync.stillAcceptingDrag(until: MenuBarPositionSync.acceptDragUntil) {
            let dragged = MenuBarPositionSync.keepDraggedPositions()
            if dragged.changed { MenuBarPositionSync.acceptDragUntil = 0 }
            return
        }
        MenuBarPositionSync.acceptDragUntil = 0
        guard let agent = MenuBarTrailingPositions.loadAgent(from: url)?.values else { return }
        let fingerprint = MenuBarPositionSync.agentFingerprint(agent)
        if fingerprint == lastSkippedAgentFingerprint { return }
        let defaults = UserDefaultsMenuBarPositions()
        let store = defaults.values
        if !store.isEmpty, let fileAgent = MenuBarTrailingPositions.load(from: url)?.values,
           !MenuBarPositionSync.needsPull(store: store, agent: fileAgent) {
            lastSkippedAgentFingerprint = MenuBarPositionSync.agentFingerprint(fileAgent)
            return
        }
        lastSkippedAgentFingerprint = fingerprint
        guard !store.isEmpty else {
            _ = MenuBarAgentOrder.adoptRoster(from: agent)
            return
        }
        guard MenuBarPositionSync.needsPull(store: store, agent: agent) else { return }
        // Pin icons we already saved. A new icon stays unpinned until it has
        // been moved to the first spot right of the arrow.
        let known = MenuBarPositionSync.statusBundles(in: store)
        let sections = MenuBarAgentOrder.adoptRoster(from: agent, onlyBundles: known)
        let pinnedBundles = Set(UserDefaultsPinnedSections().sections.keys)
        let result = MenuBarPositionSync.pull(store: store, agent: agent, sections: sections,
                                              pinnedBundles: pinnedBundles)
        if result.store != store {
            defaults.values = result.store
        }
        let updates = MenuBarPositionSync.agentUpdates(desired: result.agent, current: agent)
        guard !updates.isEmpty else { return }
        _ = MenuBarAgentOrder.adoptRoster(from: result.agent)
        do {
            try MenuBarTrailingPositions.writeAgentUpdates(updates, to: url)
        } catch {
            return
        }
        AppLog.publicLine("MenuBarOrder: wrote saved positions over a MenuBarAgent change")
        let notify = onPlaced
        DispatchQueue.main.async(execute: notify)
    }
}
