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
}

protocol MenuBarInventoryProviding: AnyObject {
    var isAuthorized: Bool { get }
    func requestAuthorization()
    // Every other app's status items, delivered on the main queue. Only meaningful
    // while nothing is hidden: once a native visibility assertion is active,
    // hidden items report stale frames.
    func snapshot(completion: @escaping ([MenuBarInventoryItem]) -> Void)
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
                if !placedByUser.contains(bundle), acrossTheArrow, pinned != position {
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
                    byUser: Bool = true) {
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
    static func updatesAfterBoundaryMove(
        items: [MenuBarInventoryItem],
        arrow: CGRect,
        alwaysHidden: CGRect?,
        isLTR: Bool,
        excluding ownBundle: String?,
        currentSection: (String) -> MenuBarSection?,
        ignoringDrags: Set<String>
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
        var updates: [(bundle: String, section: MenuBarSection)] = []
        for (bundle, frame) in frames {
            let newSection = section(of: frame, arrow: arrow, alwaysHidden: alwaysHidden, isLTR: isLTR)
            let current = currentSection(bundle)
            guard shouldApply(bundle: bundle, newSection: newSection, current: current,
                              ignoringDrags: ignoringDrags) else { continue }
            updates.append((bundle, newSection))
        }
        return updates.sorted { $0.bundle < $1.bundle }
    }
}
