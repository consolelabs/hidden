//
//  MenuBarLayout.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import CoreGraphics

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
    // The notch's left and right edges (x, the same in AppKit and Accessibility
    // frames), nil on a display without one.
    let notch: ClosedRange<CGFloat>?

    init(appKitFrame: CGRect, primaryDisplayHeight: CGFloat, notch: ClosedRange<CGFloat>? = nil) {
        self.appKitFrame = appKitFrame
        accessibilityFrame = CGRect(x: appKitFrame.minX, y: primaryDisplayHeight - appKitFrame.maxY,
                                    width: appKitFrame.width, height: appKitFrame.height)
        self.notch = notch
    }

    static func current() -> [MenuBarDisplay] {
        let screens = NSScreen.screens
        return displays(screenFrames: screens.map(\.frame), notches: screens.map { screen in
            guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
                  left.maxX <= right.minX else { return nil }
            return left.maxX...right.minX
        })
    }

    // The primary display is the first screen. It is not always the topmost
    // one: a display arranged above it has a negative Accessibility y.
    static func displays(screenFrames: [CGRect], notches: [ClosedRange<CGFloat>?] = []) -> [MenuBarDisplay] {
        guard let primary = screenFrames.first else { return [] }
        return screenFrames.enumerated().map { index, frame in
            MenuBarDisplay(appKitFrame: frame, primaryDisplayHeight: primary.height,
                           notch: index < notches.count ? notches[index] : nil)
        }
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
    // True when the last snapshot was taken while the menu bar itself was hidden
    // (System Settings › Menu Bar › "Automatically hide and show the menu bar").
    var menuBarWasHiddenAtLastSnapshot: Bool { get }
    // One process's status items, delivered on the main queue (#618).
    func snapshot(pid: pid_t, completion: @escaping ([MenuBarInventoryItem]) -> Void)
    /// Walk only the listed bundle ids (plus system owners when implemented).
    func snapshot(onlyBundles: Set<String>, completion: @escaping ([MenuBarInventoryItem]) -> Void)
}

extension MenuBarInventoryProviding {
    var menuBarWasHiddenAtLastSnapshot: Bool { return false }
    func snapshot(pid: pid_t, completion: @escaping ([MenuBarInventoryItem]) -> Void) { completion([]) }
    func snapshot(onlyBundles: Set<String>, completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        snapshot(completion: completion)
    }
}

// A read lists no app's item although macOS's own extras are there: what a read
// taken while the menu bar is auto-hidden returns (27.2.1).
enum MenuBarHiddenRead {
    static func isHidden(items: [MenuBarInventoryItem], ownItemsListed: Bool?) -> Bool {
        guard ownItemsListed == false else { return false }
        return !items.contains { item in
            guard !item.isUnreadable, let bundle = item.bundleIdentifier else { return false }
            return !MenuBarLayoutResolver.systemItemOwners.contains(bundle)
        }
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
    static let newAppSection: MenuBarSection = .hidden

    // Turns one read of the bar into the sections to apply. First sighting of an
    // app fills the table (or `newAppSection` after a launch). An app that
    // already has a section keeps it. A read, a reflow, or another icon's drag
    // must not change that section. The user changes it in Settings, and a drag
    // of that app's own icon changes it through `PinnedDragMonitor`.
    // `observed` still follows every read so relaunches can be told apart from
    // moves. `ignoringDrags` is kept for call-site compatibility; locks are
    // enforced by the drag monitor.
    //
    // `knowsAlwaysHidden` is false for a read taken without the always-hidden
    // boundary (a launch or drag read while a restriction holds the separator
    // out of the bar, or a separator frame not trusted): its `.hidden` only
    // says "left of the arrow", hidden or always hidden. Recorded as hidden, an
    // icon that sits in the always-hidden section was later read there and
    // taken for a drag, which moved the user's pinned choice (ziniao: pinned
    // Hidden, flipped to Always Hidden by the next full read). Such a read
    // keeps an observed section left of the arrow, forgets one right of it
    // (the side is known, the section is not), and a move it shows only
    // crosses the arrow: an app pinned left of it keeps its section.
    static func resolve(read: [String: MenuBarSection],
                        launchedSinceRead: Set<String>,
                        ignoringDrags: Set<String> = [],
                        placedByUser: Set<String> = [],
                        acceptObservedMoves: Bool = true,
                        followMovedIcons: Bool = false,
                        knowsAlwaysHidden: Bool = true,
                        observed: inout [String: MenuBarSection],
                        table: inout [String: MenuBarSection]) -> [String: MenuBarSection] {
        _ = placedByUser
        _ = acceptObservedMoves
        var resolved: [String: MenuBarSection] = [:]
        for (bundle, position) in read {
            let launched = launchedSinceRead.contains(bundle)
            let leftOfArrowOnly = !knowsAlwaysHidden && position == .hidden
            let seen = observed[bundle]
            let moved = leftOfArrowOnly ? seen == .visible : (seen.map { $0 != position } ?? false)
            // A section first taken from this very read is a guess the next full
            // read may correct, so it is recorded as observed, as before.
            let seededFromRead = table[bundle] == nil && !launched
            switch table[bundle] {
            case nil:
                // First sighting (or after Remove): take the read, unless this
                // launch just started, then prefer the default new-app section.
                // `ignoringDrags` is enforced by PinnedDragMonitor on ⌘-drag.
                table[bundle] = launched ? newAppSection : position
            case .some(let pinned):
                // An existing section stays on an ordinary read. After the user
                // drags, the icon whose observed section changed takes the
                // section it was dropped in. A drag lock leaves that app alone,
                // and a read that only says "left of the arrow" keeps a
                // section the app already knows there.
                // The flip is a drag of this app's own icon, or a read taken
                // without the always-hidden boundary that finds an app observed
                // right of the arrow: that read knows the side but not the
                // section, so the stale section goes. An ignored drag leaves
                // that app alone either way, and a launch keeps its first read.
                if !ignoringDrags.contains(bundle), !launched, pinned != position,
                   (followMovedIcons && moved) || (leftOfArrowOnly && seen == .visible) {
                    table[bundle] = leftOfArrowOnly && pinned != .visible ? pinned : position
                }
            }
            if !leftOfArrowOnly || seededFromRead {
                observed[bundle] = position
            } else if seen == nil || seen == .visible {
                observed.removeValue(forKey: bundle)
            }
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
                        placed: MenuBarPlacedMemory = UserDefaultsPlacedSections(),
                        notifyEngine: Bool = true) {
        guard !updates.isEmpty else { return }
        var next = table.sections
        var placedBundles = placed.bundles
        for update in updates {
            next[update.bundle] = update.section
            placedBundles.insert(update.bundle)
        }
        table.sections = next
        placed.bundles = placedBundles
        if notifyEngine {
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
        }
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
    /// Posted when the user finishes a menu-bar reorder (mouse up or equivalent).
    static let menuBarDragEnded = Notification.Name("menuBarDragEnded")
    /// A running app gained a status item; MenuBarAgent may list it shortly.
    static let menuBarNewStatusIconExpected = Notification.Name("menuBarNewStatusIconExpected")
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
    // Every such system extra, wherever it sits. A new one (a Live Activity) lands
    // left of the arrow, and the reporter of #610 could not ⌘-drag it out (not
    // measured here: ⌘-drag does not register over VNC on 27.3), so where it sits
    // does not say whether the user wants it shown.
    var unprovenSystemItems: [String] = []
    // Apps macOS will not keep although their bundle id is allowed, by bundle,
    // with the name Preferences shows. Kept whatever section they are in, as
    // pinned sections may move them after the read.
    var appsMacOSHides: [String: String] = [:]
    // The active display's menu bar overflowed (a narrow display, or a bar
    // crowded up to the notch), and macOS lists only the items that fit, so
    // apps are missing from `sections`.
    var isIncomplete = false

    // An incomplete read with the apps it missed taken from an earlier read.
    func fillingIn(from earlier: MenuBarLayout) -> MenuBarLayout {
        var layout = self
        layout.sections.merge(earlier.sections) { current, _ in current }
        layout.appsMacOSHides.merge(earlier.appsMacOSHides) { current, _ in current }
        return layout
    }

    // The macOS extras row is pinned to Visible: every system extra counts as one
    // the user wants shown, whichever side of the arrow macOS put it on.
    mutating func countSystemExtrasAsVisible() {
        for identifier in unprovenSystemItems where !unprovenVisibleSystemItems.contains(identifier) {
            unprovenVisibleSystemItems.append(identifier)
        }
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

    // On a display with a notch, macOS 27 drops the items that no longer fit
    // right of it from Accessibility and shows no chevron: the read looks
    // complete although apps are missing. A full bar is told by its leftmost
    // item, which sits this close to the notch at most. Measured on a MacBook
    // Air (Mac17,3, 1710 x 1112 points), macOS 27.2.1, notch's right edge at
    // x = 959: with the bar full, the leftmost item started at x = 1003, 44
    // points from the notch, and adding Hidden Bar's arrow dropped the leftmost
    // app 0.2 s after launch, before the first read. The margin adds one more
    // slot (an item and its spacing), so a bar with no room for another item
    // counts as full. Counting a bar full that is not costs one more read
    // after the collapse.
    static let notchCrowdingMargin: CGFloat = 80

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
                layout.unprovenSystemItems.append(identifier)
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
        if let arrowDisplay = arrowDisplay,
           isCrowdedUpToNotch(inventory: inventory, display: arrowDisplay, isLTR: isLTR) {
            layout.isIncomplete = true
        }
        return layout
    }

    // Whether the items on `display` reach as close to its notch as a full bar
    // puts them (`notchCrowdingMargin`). Items extend away from the notch on the
    // side where the menu bar's extras are: right of it, or left of it in a
    // right-to-left layout. Unreadable items have no frame and say nothing.
    static func isCrowdedUpToNotch(inventory: [MenuBarInventoryItem], display: MenuBarDisplay, isLTR: Bool) -> Bool {
        guard let notch = display.notch else { return false }
        let frames = inventory.filter { !$0.isUnreadable && $0.frame.width > 0 }
            .map(\.frame)
            .filter { display.accessibilityFrame.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        if isLTR {
            guard let leftmost = frames.filter({ $0.minX >= notch.upperBound }).map(\.minX).min() else { return false }
            return leftmost - notch.upperBound <= notchCrowdingMargin
        }
        guard let rightmost = frames.filter({ $0.maxX <= notch.lowerBound }).map(\.maxX).max() else { return false }
        return notch.lowerBound - rightmost <= notchCrowdingMargin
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
/// An empty store takes the agent's table. Launch merges the saved table,
/// places controls, then renumbers icons into the 10 / arrow+10 / separator+10
/// bands. After that the saved numbers stay: a drift is written back; a drag
/// or a section change updates the saved numbers first.
enum MenuBarPositionSync {
    static let arrowKey = "status:com.dwarvesv.minimalbar::hiddenbar_expandcollapse"
    static let separatorKey = "status:com.dwarvesv.minimalbar::hiddenbar_terminate"
    /// Autosave duplicate of our controls; throws off band math and MenuBarAgent.
    private static let legacyAutosavePrefix = "status:Hidden Bar::"

    /// Drops autosave ghosts and non-canonical control rows (e.g. 49600 / 49700).
    static func sanitizePositionTable(_ table: [String: Double]) -> [String: Double] {
        table.filter { key, value in
            if key.hasPrefix(legacyAutosavePrefix) { return false }
            if key.hasSuffix("::hiddenbar_expandcollapse") || key.hasSuffix("::hiddenbar_terminate") {
                return key.hasPrefix("status:com.dwarvesv.minimalbar::")
            }
            if value > 50_000 { return false }
            return true
        }
    }

    /// Slot 0 is the clock-edge position macOS writes after a drag. A positive
    /// fraction under half a point is still not a placement.
    static func isReliableAgentSlot(_ value: Double) -> Bool {
        value == 0 || value > 0.5
    }

    /// A small positive number is a system module, not an icon the user dragged.
    /// Zero is the clock edge and stays.
    static func isModuleParkedSlot(_ value: Double) -> Bool {
        value > 0 && value < 20
    }

    /// macOS often parks a brand-new icon on a huge trailing number.
    static func looksLikeMacOSNewIconDrop(_ value: Double) -> Bool {
        value > 10_000
    }

    /// System modules (Clock, BentoBox, …) sit on small trailing numbers; the arrow is not one.
    private static let controlSlotFloor = 100.0

    /// When MenuBarAgent parks our controls beside system modules, keep prefs.
    private static func preferSavedControlSlots(store: [String: Double], result: inout Result) {
        if let saved = store[arrowKey], saved >= controlSlotFloor {
            let current = result.agent[arrowKey] ?? saved
            if current < controlSlotFloor || current + 20 < saved {
                result.agent[arrowKey] = saved
                result.store[arrowKey] = saved
            }
        }
        if let saved = store[separatorKey] {
            let arrow = result.agent[arrowKey] ?? store[arrowKey] ?? 0
            let current = result.agent[separatorKey] ?? saved
            if current < arrow + 5 || current + 20 < saved {
                result.agent[separatorKey] = saved
                result.store[separatorKey] = saved
            }
        }
    }

    struct Result: Equatable {
        var store: [String: Double]
        var agent: [String: Double]
    }

    static func launch(store: [String: Double], agent: [String: Double],
                       sections: [String: MenuBarSection] = [:]) -> Result {
        let store = sanitizePositionTable(store)
        let agent = sanitizePositionTable(agent)
        guard !store.isEmpty else { return Result(store: agent, agent: agent) }
        var result = merge(store: store, agent: agent, storeWinsKnownKeys: true, sections: sections)
        placeControls(on: &result, sections: sections)
        return result
    }

    /// Saved slots stay. Only an icon the store has never seen is given a slot,
    /// in the hidden band. Launch must not recompute the arrow or existing icons.
    static func launchKeepingSavedOrder(store: [String: Double], agent: [String: Double],
                                        sections: [String: MenuBarSection] = [:]) -> Result {
        let store = sanitizePositionTable(store)
        let agent = sanitizePositionTable(agent)
        guard !store.isEmpty else { return Result(store: agent, agent: agent) }
        var result = merge(store: store, agent: agent, storeWinsKnownKeys: true, sections: sections)
        for (key, value) in store {
            result.store[key] = value
            result.agent[key] = value
        }
        return result
    }

    /// Saved numbers MenuBarAgent is not showing. Launch writes these back so a
    /// relaunch cannot leave icons on the slots MenuBarAgent chose by itself.
    static func savedSlotsToRestore(store: [String: Double], agent: [String: Double]) -> [String: Double] {
        var updates: [String: Double] = [:]
        for (key, value) in store {
            guard let live = agent[key], live != value else { continue }
            updates[key] = value
        }
        return updates
    }

    /// Keys already saved stay where they are. Only a key the store has never
    /// seen is written back to MenuBarAgent.
    static func agentUpdatesForUnsavedKeys(desired: [String: Double],
                                           current: [String: Double],
                                           saved: [String: Double]) -> [String: Double] {
        agentUpdates(desired: desired, current: current).filter { saved[$0.key] == nil }
    }

    /// Startup merge before `launchRegionLayout`. MenuBarAgent wins on overlapping
    /// keys so a stale prefs table cannot pin the arrow or bands before renumber.
    static func launchHonoringMenuBarAgent(store: [String: Double], agent: [String: Double],
                                           sections: [String: MenuBarSection] = [:]) -> Result {
        let store = sanitizePositionTable(store)
        let agent = sanitizePositionTable(agent)
        guard !store.isEmpty else { return Result(store: agent, agent: agent) }
        var result = merge(store: store, agent: agent, storeWinsKnownKeys: false, sections: sections)
        preferSavedControlSlots(store: store, result: &result)
        placeControls(on: &result, sections: sections)
        return result
    }

    /// Applies the same slot bands as after a menu-bar drag, using each icon's
    /// current number only to decide visible / hidden / always-hidden.
    static func renumberLaunchResult(_ result: Result,
                                     sections: [String: MenuBarSection]) -> Result {
        launchRegionLayout(result, sections: sections)
    }

    /// When MenuBarAgent shows a pinned icon past the always-hidden separator,
    /// promote its saved section before band alignment (CorpLink-style drops).
    @discardableResult
    static func promotePinnedSectionsFromAgent(agent: [String: Double],
                                               store: [String: Double]) -> Bool {
        guard pinnedSectionsFeatureEnabled else { return false }
        let pinTable = UserDefaultsPinnedSections()
        var table = pinTable.sections
        guard !table.isEmpty else { return false }
        let arrow = agent[arrowKey] ?? store[arrowKey]
        let separator = agent[separatorKey] ?? store[separatorKey]
        let locks = UserDefaultsDragLocks().bundles
        let placed = UserDefaultsPlacedSections().bundles
        let trail = MenuBarTrailingPositions(values: agent)
        var updates: [(section: MenuBarSection, bundle: String)] = []
        for bundle in table.keys.sorted() {
            guard let position = trail.mostVisiblePosition(bundle: bundle) else { continue }
            let implied = section(of: position, arrow: arrow, separator: separator)
            guard let current = table[bundle] else { continue }
            guard PinnedDragApply.shouldApply(bundle: bundle, newSection: implied, current: current,
                                              ignoringDrags: locks) else { continue }
            if placed.contains(bundle), current == .hidden, implied == .alwaysHidden,
               let separator, position <= separator + 0.001 {
                continue
            }
            if implied != current { updates.append((implied, bundle)) }
        }
        guard !updates.isEmpty else { return false }
        PinnedSectionEdits.setMany(updates, in: pinTable, notifyEngine: false)
        return true
    }

    /// MenuBarAgent's on-screen order into prefs (icons, modules, controls).
    static func syncStoreMirroringAgent(store: [String: Double],
                                        agent: [String: Double]) -> [String: Double] {
        var next = store
        for (key, value) in agent {
            if key == arrowKey || key == separatorKey {
                next[key] = value
                continue
            }
            guard isPlaceableIcon(key) || key.hasPrefix("module:") else { continue }
            guard isReliableAgentSlot(value) else { continue }
            next[key] = value
        }
        return next
    }

    /// Copy a pinned app's Agent slots into prefs, one icon at a time.
    /// Another icon of the same app sitting closer to the clock must not
    /// drag a sibling from a different band along with it.
    static func storePinnedSlotsFromAgent(_ store: [String: Double],
                                          agent: [String: Double],
                                          sections: [String: MenuBarSection]) -> [String: Double] {
        let arrow = agent[arrowKey] ?? store[arrowKey]
        let separator = agent[separatorKey] ?? store[separatorKey]
        var next = store
        for bundle in sections.keys {
            guard let pinned = sections[bundle] else { continue }
            for (key, value) in agent where appBundle(of: key) == bundle && isPlaceableIcon(key) {
                let implied = section(of: value, arrow: arrow, separator: separator)
                guard pinnedSectionMatches(pinned, observed: implied) else { continue }
                next[key] = value
            }
        }
        return next
    }

    /// Pinned always-hidden icons keep MenuBarAgent's slot; launch renumber must not drag them inward.
    static func restorePinnedAlwaysHiddenFromRawAgent(_ result: Result,
                                                      rawAgent: [String: Double],
                                                      sections: [String: MenuBarSection]) -> Result {
        var next = result
        for (bundle, pin) in sections where pin == .alwaysHidden || pin == .forcedHidden {
            for (key, value) in rawAgent where appBundle(of: key) == bundle {
                next.store[key] = value
                next.agent[key] = value
            }
        }
        return next
    }

    /// Promote pins and copy matching Agent slots; never `placing()` other icons.
    private static func finishPinnedStoreLight(store: [String: Double],
                                               agent: [String: Double]) -> Result {
        _ = promotePinnedSectionsFromAgent(agent: agent, store: store)
        let pins = UserDefaultsPinnedSections().sections
        var merged = store
        merged = storePinnedSlotsFromAgent(merged, agent: agent, sections: pins)
        return Result(store: merged, agent: agent)
    }

    private static func finishPinnedStoreAfterAgentChange(storeBefore: [String: Double],
                                                          store: [String: Double],
                                                          agent: [String: Double]) -> Result {
        let light = finishPinnedStoreLight(store: store, agent: agent)
        let pins = UserDefaultsPinnedSections().sections
        return dragPinnedAlignment(light, sections: pins)
    }

    /// Startup: pinned apps into their section, align controls, renumber slots.
    static func launchRegionLayout(_ result: Result,
                                   sections: [String: MenuBarSection]) -> Result {
        guard result.agent[arrowKey] != nil else { return result }
        _ = promotePinnedSectionsFromAgent(agent: result.agent, store: result.store)
        // The caller's pins win; the stored table fills the gaps.
        let sections = UserDefaultsPinnedSections().sections.merging(sections) { caller, _ in caller }
        var working = result
        working.store = storePinnedSlotsFromAgent(working.store, agent: working.agent, sections: sections)
        var next = alignPinnedIconsToSections(working, sections: sections)
        placeControls(on: &next, sections: sections)
        next = renumberFromAgentOrder(agent: next.agent, sections: sections)
        placeControls(on: &next, sections: sections)
        return next
    }

    /// After an icon drag: move only pinned apps that landed in the wrong band.
    /// Does not renumber the whole bar (that stays on launch).
    static func dragPinnedAlignment(_ result: Result,
                                    sections: [String: MenuBarSection]) -> Result {
        alignPinnedIconsToSections(result, sections: sections)
    }

    /// Moves pinned bundles whose MenuBarAgent number sits in the wrong band.
    static func alignPinnedIconsToSections(_ result: Result,
                                           sections: [String: MenuBarSection]) -> Result {
        guard let arrow = result.store[arrowKey] ?? result.agent[arrowKey], !sections.isEmpty else {
            return result
        }
        let separator = result.store[separatorKey] ?? result.agent[separatorKey]
        var next = result
        let sectionOrder: [MenuBarSection] = [.alwaysHidden, .forcedHidden, .hidden, .visible]
        for target in sectionOrder {
            for bundle in sections.keys.sorted() where sections[bundle] == target {
                let table = MenuBarTrailingPositions(values: next.agent)
                guard let position = table.mostVisiblePosition(bundle: bundle) else { continue }
                let observed = section(of: position, arrow: arrow, separator: separator)
                guard !pinnedSectionMatches(target, observed: observed) else { continue }
                let placed = placing(target, of: bundle, store: next.store, agent: next.agent)
                next = Result(store: placed.store, agent: placed.agent)
            }
        }
        return next
    }

    private static func pinnedSectionMatches(_ pinned: MenuBarSection, observed: MenuBarSection) -> Bool {
        if pinned == observed { return true }
        if pinned == .forcedHidden, observed == .alwaysHidden { return true }
        return false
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

    /// The file and the cache can disagree while a drop is landing. MenuBarAgent
    /// publishes the drop to its cfprefsd cache first and the file flush lags,
    /// so during a session prefer the source that actually moved this session's
    /// icons (the snapshot is the shared reference). Without a session the file
    /// owns the row: a stale cache falling through would re-drag the bands.
    static func agentAfterDrag(store: [String: Double], file: [String: Double]?,
                               cache: [String: Double]?) -> [String: Double]? {
        if let file, !sessionIconMoves(in: file).isEmpty { return file }
        if let cache, !sessionIconMoves(in: cache).isEmpty { return cache }
        if let file, !draggedKeys(store: store, agent: file).isEmpty { return file }
        // Once the committed file matches the store, the file owns the row: a
        // stale cache falling through here would re-drag the bands on every
        // retry and re-spread them a second time per drop.
        if let file { return file }
        if let cache, !draggedKeys(store: store, agent: cache).isEmpty { return cache }
        return cache ?? file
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
            if key == arrowKey || key == separatorKey { return false }
            return current != value
        }
    }

    /// MenuBarAgent at mouse-down. Drag sync only adopts the sole moved app.
    static var dragSessionAgentSnapshot: [String: Double]?

    /// Prefs at mouse-down. MenuBarAgent may already show the drop before this snapshot runs.
    static var dragSessionStoreSnapshot: [String: Double]?

    /// Quartz pointer at mouse-down. A click that leaves the pointer here is not a drag,
    /// even when MenuBarAgent rewrites the position file while the bar hides or shows.
    static var dragSessionPointer: CGPoint?

    /// Quartz pointer of the press that is ending. A later click updates this
    /// even when an earlier drag session is still open.
    static var menuBarPressPointer: CGPoint?

    /// The press that just ended moved the pointer. A click leaves this false,
    /// so a reflow during hide or show is not saved as a drag.
    static var dragSessionDidMovePointer = false

    /// Pointer at mouse-up of the current press. A later move is not this press.
    static var menuBarReleasePointer: CGPoint?

    /// Mouse-up already decided whether this press was a drag.
    static var menuBarPressSettled = false

    /// The monitor saw the pointer move during this press. Menu-bar drags
    /// report that movement even when the later pointer sample matches the start.
    static var menuBarPressDidMove = false

    /// Accessibility: which app's icon was under the pointer at mouse-down.
    static var preferredDragBundle: String?

    /// Until this instant, do not save a neighbor as the drop. Accessibility may
    /// still be naming the grabbed icon, or MenuBarAgent may still be writing its slot.
    static var deferNeighborAdoptUntil: TimeInterval = 0

    /// One solo icon adopt per drop window; retries must not pick a second bundle.
    private static var soloDragAdoptCommitted = false

    private static var loggedDragSyncReady = false

    static func setPreferredDragBundle(_ bundle: String?) {
        preferredDragBundle = bundle
    }

    static func beginDragSession(agent: [String: Double]? = nil,
                                 store storeOverride: [String: Double]? = nil) {
        if dragSessionAgentSnapshot != nil, isMenuBarDragInProgress() {
            return
        }
        if !loggedDragSyncReady {
            loggedDragSyncReady = true
            AppLog.publicDiagnostic("MenuBarOrder: drag sync ready (solo-icon adopt from MenuBarAgent)")
        }
        postDragRenumberGeneration &+= 1
        pendingPinSectionNotify = false
        soloDragAdoptCommitted = false
        mirrorStableAgent = nil
        mirrorCommittedSession = false
        let store = sanitizePositionTable(storeOverride ?? UserDefaultsMenuBarPositions().values)
        dragSessionStoreSnapshot = store
        dragSessionAgentSnapshot = agent
            ?? agentForDragSync(store: store)
            ?? freshestAgentPositions()
            ?? [:]
        dragSessionPointer = currentQuartzPointer()
        if menuBarPressPointer == nil {
            menuBarPressPointer = dragSessionPointer
        }
        menuBarPressSettled = false
        dragSessionDidMovePointer = false
        menuBarPressDidMove = false
        sessionExpectsControlBoundaryAdopt = false
        deferNeighborAdoptUntil = 0
        let count = dragSessionAgentSnapshot?.count ?? 0
        AppLog.publicDiagnostic("MenuBarOrder: drag began count=\(count)")
    }

    static func endDragSession() {
        dragSessionAgentSnapshot = nil
        dragSessionStoreSnapshot = nil
        dragSessionPointer = nil
        preferredDragBundle = nil
        soloDragAdoptCommitted = false
        sessionExpectsControlBoundaryAdopt = false
        deferNeighborAdoptUntil = 0
        mirrorCommittedSession = false
    }

    static func noteMenuBarPressBegan() {
        menuBarPressPointer = currentQuartzPointer()
        menuBarReleasePointer = nil
        menuBarPressSettled = false
        menuBarPressDidMove = false
    }

    static func noteMenuBarPressMoved() {
        menuBarPressDidMove = true
    }

    /// Sample the pointer while the button is down. A drag moves away from
    /// the press start before the mouse comes up.
    static func noteMenuBarPointerSample() {
        if dragPointerMoved(from: menuBarPressPointer ?? dragSessionPointer,
                            to: currentQuartzPointer()) {
            menuBarPressDidMove = true
        }
    }

    /// A press is a drag when the monitor saw movement, or the pointer left the start.
    static func pressWasDrag(monitorMoved: Bool, start: CGPoint?, end: CGPoint?) -> Bool {
        monitorMoved || dragPointerMoved(from: start, to: end)
    }

    static func noteMenuBarPressEnded() {
        menuBarReleasePointer = currentQuartzPointer()
    }

    /// The pointer moved far enough to be a drag. A file rewrite alone is not.
    static func dragPointerMoved(from start: CGPoint?, to end: CGPoint?) -> Bool {
        guard let start, let end else { return false }
        return pointerMoved(from: start, to: end)
    }

    static func currentQuartzPointer() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    static func iconKeys(forBundle bundle: String, in table: [String: Double]) -> Set<String> {
        Set(table.keys.filter { isDragCandidateIconKey($0) && appBundle(of: $0) == bundle })
    }

    /// When AX names the grabbed icon, prefer it over neighbor motion in MenuBarAgent.
    static func adoptKeysForPreferredDragBundle(store: [String: Double],
                                                agent: [String: Double],
                                                snapshot: [String: Double],
                                                storeDrift: Set<String>,
                                                sessionIcons: Set<String>) -> Set<String> {
        guard let bundle = preferredDragBundle else { return [] }
        let prefKeys = iconKeys(forBundle: bundle, in: agent)
        guard !prefKeys.isEmpty else { return [] }
        let pins = UserDefaultsPinnedSections().sections
        let mismatch = iconKeysWithPinnedSectionMismatch(in: agent, store: store, sections: pins)
        let candidate = prefKeys.filter {
            sessionIcons.contains($0) || storeDrift.contains($0) || mismatch.contains($0)
        }
        // The grabbed icon stayed put. Do not adopt it, and do not adopt a neighbor.
        guard !candidate.isEmpty else { return [] }
        let pool = Set(candidate)
        let adopted = keysAdoptedFromDrag(pool, agent: agent, snapshot: snapshot, store: store)
        if !adopted.isEmpty { return adopted }
        if pool.count == 1 { return pool }
        let bundles = Set(pool.compactMap { appBundle(of: $0) })
        return bundles.count == 1 && bundles.contains(bundle) ? pool : []
    }

    /// Icons whose MenuBarAgent slot changed between mouse-down and drop.
    private static func sessionIconMoves(in agent: [String: Double]) -> Set<String> {
        Set(keysKeptFromDrag(keysMovedSinceDragSession(in: agent))
            .filter { isDragCandidateIconKey($0) })
    }

    /// Pinned app whose MenuBarAgent slot sits in a different band than its saved section.
    static func iconKeysWithPinnedSectionDrift(in agent: [String: Double],
                                               store: [String: Double],
                                               sections: [String: MenuBarSection]) -> Set<String> {
        guard pinnedSectionsFeatureEnabled, !sections.isEmpty else { return [] }
        guard let arrow = agent[arrowKey] ?? store[arrowKey] else { return [] }
        let separator = agent[separatorKey] ?? store[separatorKey]
        let table = MenuBarTrailingPositions(values: agent)
        let locks = UserDefaultsDragLocks().bundles
        let drift = Set(draggedKeys(store: store, agent: agent).filter { isDragCandidateIconKey($0) })
        guard !drift.isEmpty else { return [] }
        var keys: Set<String> = []
        for bundle in Set(drift.compactMap({ appBundle(of: $0) })).sorted() {
            guard let current = sections[bundle] else { continue }
            let position = table.mostVisiblePosition(bundle: bundle)
                ?? drift.filter { appBundle(of: $0) == bundle }.compactMap { agent[$0] }.min()
            guard let position else { continue }
            let implied = section(of: position, arrow: arrow, separator: separator)
            guard PinnedDragApply.shouldApply(bundle: bundle, newSection: implied, current: current,
                                              ignoringDrags: locks) else { continue }
            for key in drift where appBundle(of: key) == bundle {
                keys.insert(key)
            }
        }
        return keys
    }

    /// Pinned bundle whose MenuBarAgent band no longer matches its saved section,
    /// even when prefs and Agent already agree on slot numbers (launch mirror).
    static func iconKeysWithPinnedSectionMismatch(in agent: [String: Double],
                                                  store: [String: Double],
                                                  sections: [String: MenuBarSection]) -> Set<String> {
        guard pinnedSectionsFeatureEnabled, !sections.isEmpty else { return [] }
        guard let arrow = agent[arrowKey] ?? store[arrowKey] else { return [] }
        let separator = agent[separatorKey] ?? store[separatorKey]
        let trail = MenuBarTrailingPositions(values: agent)
        let locks = UserDefaultsDragLocks().bundles
        let placed = UserDefaultsPlacedSections().bundles
        var keys: Set<String> = []
        for bundle in sections.keys.sorted() {
            guard let current = sections[bundle],
                  let position = trail.mostVisiblePosition(bundle: bundle) else { continue }
            let implied = section(of: position, arrow: arrow, separator: separator)
            guard PinnedDragApply.shouldApply(bundle: bundle, newSection: implied, current: current,
                                              ignoringDrags: locks) else { continue }
            if placed.contains(bundle), current == .hidden, implied == .alwaysHidden,
               let separator, position <= separator + 0.001 {
                continue
            }
            guard implied != current else { continue }
            for key in agent.keys where appBundle(of: key) == bundle && isDragCandidateIconKey(key) {
                keys.insert(key)
            }
        }
        return keys
    }

    private static let minDominantStoreDrift = 15.0

    /// When MenuBarAgent did not move during the drag session, adopt the bundle
    /// whose prefs lag is clearly larger than every other drifting icon.
    static func adoptKeysFromDominantStoreDrift(_ storeDrift: Set<String>,
                                               agent: [String: Double],
                                               snapshot: [String: Double],
                                               store: [String: Double]) -> Set<String> {
        let statusKeys = Set(storeDrift.filter { isPlaceableIcon($0) })
        let moduleKeys = storeDrift.filter { $0.hasPrefix("module:") }
        if statusKeys.isEmpty {
            return moduleKeys.count == 1 ? Set(moduleKeys) : []
        }
        let byBundle = Dictionary(grouping: statusKeys, by: { appBundle(of: $0)! })
        var scores: [(bundle: String, delta: Double)] = []
        for (bundle, bundleKeys) in byBundle {
            let delta = bundleKeys.reduce(0.0) { sum, key in
                let now = agent[key] ?? 0
                let was = snapshot[key] ?? now
                var score = abs(now - was)
                if let saved = store[key] { score = max(score, abs(now - saved)) }
                return sum + score
            }
            scores.append((bundle, delta))
        }
        scores.sort { $0.delta > $1.delta }
        guard let best = scores.first, best.delta >= minDominantStoreDrift else { return [] }
        if scores.count == 1 {
            return Set(statusKeys.filter { appBundle(of: $0) == best.bundle })
        }
        let runnerUp = scores[1].delta
        guard best.delta >= runnerUp * 2, runnerUp >= 0.5 else { return [] }
        return Set(statusKeys.filter { appBundle(of: $0) == best.bundle })
    }

    /// MenuBarAgent already had the drop at mouse-down; prefs alone still lag.
    private static func iconKeysWithPrefsLagOnly(in agent: [String: Double]) -> Set<String> {
        guard let storeStart = dragSessionStoreSnapshot,
              let snapshot = dragSessionAgentSnapshot else { return [] }
        var keys: Set<String> = []
        for key in draggedKeys(store: storeStart, agent: agent) where isDragCandidateIconKey(key) {
            guard let drop = agent[key], let snap = snapshot[key] else { continue }
            guard abs(drop - snap) < 0.5 else { continue }
            guard let saved = storeStart[key], abs(drop - saved) > 0.5 else { continue }
            keys.insert(key)
        }
        return keys
    }

    /// Adopt only when every key belongs to the same bundle (no ranking guesses).
    private static func keysWhenSoleBundle(_ keys: Set<String>,
                                           agent: [String: Double],
                                           store: [String: Double]) -> Set<String> {
        guard !keys.isEmpty else { return [] }
        let appKeys = Set(keys.filter { isDragCandidateIconKey($0) })
        guard !appKeys.isEmpty else { return [] }
        let statusKeys = appKeys.filter { isPlaceableIcon($0) }
        let moduleKeys = appKeys.filter { $0.hasPrefix("module:") }
        if statusKeys.isEmpty, moduleKeys.count == 1 { return Set(moduleKeys) }
        let bundles = Set(statusKeys.compactMap { appBundle(of: $0) })
        guard bundles.count == 1 else { return [] }
        return keysAdoptedFromDrag(appKeys, agent: agent,
                                   snapshot: dragSessionAgentSnapshot, store: store)
    }

    static func keysMovedSinceDragSession(in agent: [String: Double]) -> Set<String> {
        guard let start = dragSessionAgentSnapshot else { return [] }
        var keys: Set<String> = []
        for (key, value) in agent where start[key] != value {
            keys.insert(key)
        }
        for key in start.keys where agent[key] == nil {
            keys.insert(key)
        }
        return keys
    }

    private static func isDragCandidateIconKey(_ key: String) -> Bool {
        isPlaceableIcon(key) || key.hasPrefix("module:")
    }

    static func soleDraggedBundle(appKeys: Set<String>, agent: [String: Double],
                                  snapshot: [String: Double],
                                  store: [String: Double]? = nil) -> String? {
        let keys = appKeys.filter { isPlaceableIcon($0) }
        let byBundle = Dictionary(grouping: keys, by: { appBundle(of: $0)! })
        guard !byBundle.isEmpty else { return nil }
        if byBundle.count == 1 { return byBundle.keys.first }
        var best: (bundle: String, delta: Double)?
        for (bundle, bundleKeys) in byBundle {
            let delta = bundleKeys.reduce(0.0) { sum, key in
                let now = agent[key] ?? 0
                let was = snapshot[key] ?? now
                var score = abs(now - was)
                if let store, let saved = store[key] {
                    score = max(score, abs(now - saved))
                }
                return sum + score
            }
            if let current = best {
                if delta > current.delta { best = (bundle, delta) }
            } else {
                best = (bundle, delta)
            }
        }
        return best?.bundle
    }

    static func keysAdoptedFromDrag(_ keys: Set<String>, agent: [String: Double],
                                    snapshot: [String: Double]?,
                                    store: [String: Double]? = nil) -> Set<String> {
        let appKeys = Set(keys.filter { isDragCandidateIconKey($0) })
        guard !appKeys.isEmpty else { return [] }
        let statusKeys = appKeys.filter { isPlaceableIcon($0) }
        let moduleKeys = appKeys.filter { $0.hasPrefix("module:") }
        if statusKeys.isEmpty, moduleKeys.count == 1 { return Set(moduleKeys) }
        guard let sole = soleDraggedBundle(appKeys: Set(statusKeys), agent: agent,
                                           snapshot: snapshot ?? [:], store: store) else {
            return []
        }
        return Set(statusKeys.filter { appBundle(of: $0) == sole })
    }

    static func agentWritesFromStore(_ store: [String: Double], agent: [String: Double]) -> [String: Double] {
        var updates: [String: Double] = [:]
        for (key, value) in store where agent[key] != value {
            updates[key] = value
        }
        return updates
    }

    /// Icon adopt copies MenuBarAgent into prefs only; macOS already owns layout.
    static func keysNeedingAgentWriteAfterDrag(store: [String: Double],
                                               agent: [String: Double],
                                               storeBefore: [String: Double],
                                               adopted: Set<String>) -> Set<String> {
        _ = store
        _ = agent
        _ = storeBefore
        return adopted
    }

    /// Arrow or separator motion at or under this is a nudge, not a control drag.
    private static let controlNudgeLimit = 64.0

    /// One icon shifting by at most this, beside a control move, is MenuBarAgent's
    /// nudge. A farther move is the icon the user dropped.
    private static let iconNudgeBesideControlDrag = 2.0

    /// Write only keys that need adjustment: the dropped icon, saved controls,
    /// and pinned placement for that bundle.
    static func agentWritesAfterKeepDrag(store: [String: Double], agent: [String: Double],
                                         storeBefore: [String: Double],
                                         adopted: Set<String>) -> [String: Double] {
        let writeKeys = keysNeedingAgentWriteAfterDrag(store: store, agent: agent,
                                                       storeBefore: storeBefore, adopted: adopted)
        let bundles = Set(adopted.compactMap { appBundle(of: $0) })
        var updates = agentWritesForBundles(store: store, agent: agent, keys: writeKeys, bundles: bundles)
        // A small control move during an icon drag is MenuBarAgent's nudge.
        // Put the saved slot back so the section boundary stays where it was.
        for key in [arrowKey, separatorKey] {
            guard let saved = store[key], let live = agent[key] else { continue }
            let delta = abs(saved - live)
            if delta > 0.5, delta <= controlNudgeLimit {
                updates[key] = saved
            }
        }
        return updates
    }

    static func agentWritesForBundles(store: [String: Double], agent: [String: Double],
                                      keys: Set<String>, bundles: Set<String>) -> [String: Double] {
        var updates: [String: Double] = [:]
        for key in keys {
            guard let value = store[key], agent[key] != value else { continue }
            if let bundle = appBundle(of: key), !bundles.contains(bundle) { continue }
            updates[key] = value
        }
        return updates
    }

    /// True while a pointer-moved drop should not guess a neighbor.
    private static func shouldWaitToNameTheDraggedIcon(sessionIcons: Set<String>) -> Bool {
        guard Date().timeIntervalSinceReferenceDate < deferNeighborAdoptUntil else { return false }
        guard menuBarPressDidMove || dragSessionDidMovePointer else { return false }
        if preferredDragBundle != nil { return true }
        return Set(sessionIcons.compactMap { appBundle(of: $0) }).count > 1
    }

    /// The icon keys Hidden Bar should take from MenuBarAgent for this drop.
    static func adoptKeysForDrag(store: [String: Double], agent: [String: Double]) -> Set<String> {
        guard let snapshot = dragSessionAgentSnapshot else {
            let storeDrift = Set(draggedKeys(store: store, agent: agent).filter { isDragCandidateIconKey($0) })
            return storeDrift.count == 1 ? storeDrift : []
        }
        let sessionAll = keysMovedSinceDragSession(in: agent)
        let sessionIcons = sessionIconMoves(in: agent)
        let controlOnlyMove = sessionAll.contains(where: { $0 == arrowKey || $0 == separatorKey })
            && sessionIcons.isEmpty
        if controlOnlyMove { return [] }
        if !movedControlKeys(store: store, agent: agent).isEmpty { return [] }
        let storeDrift = Set(draggedKeys(store: store, agent: agent).filter { isDragCandidateIconKey($0) })
        let preferred = adoptKeysForPreferredDragBundle(store: store, agent: agent, snapshot: snapshot,
                                                        storeDrift: storeDrift, sessionIcons: sessionIcons)
        if !preferred.isEmpty { return preferred }
        // The grabbed icon is named but its slot has not landed, or several apps
        // shifted before Accessibility named the icon. Saving a neighbor now
        // writes the real drop back to its old slot.
        if shouldWaitToNameTheDraggedIcon(sessionIcons: sessionIcons) { return [] }
        // A click must not adopt a neighbor. A press that moved the pointer
        // still adopts the icon that actually moved when the hit name stayed put.
        if preferredDragBundle != nil, !menuBarPressDidMove, !dragSessionDidMovePointer { return [] }
        var pool = sessionIcons
        if !sessionIcons.isEmpty, !storeDrift.isEmpty {
            let overlap = sessionIcons.intersection(storeDrift)
            if !overlap.isEmpty { pool = overlap }
        } else if pool.isEmpty {
            pool = keysWhenSoleBundle(iconKeysWithPrefsLagOnly(in: agent), agent: agent,
                                      store: dragSessionStoreSnapshot ?? store)
            if pool.isEmpty {
                let pins = UserDefaultsPinnedSections().sections
                let pinDrift = iconKeysWithPinnedSectionDrift(in: agent, store: store, sections: pins)
                pool = keysWhenSoleBundle(pinDrift, agent: agent,
                                          store: dragSessionStoreSnapshot ?? store)
                if pool.isEmpty, sessionIcons.isEmpty {
                    let mismatch = iconKeysWithPinnedSectionMismatch(in: agent, store: store,
                                                                     sections: pins)
                    pool = keysWhenSoleBundle(mismatch, agent: agent,
                                              store: dragSessionStoreSnapshot ?? store)
                }
            }
        }
        if !pool.isEmpty {
            let adopted = keysAdoptedFromDrag(pool, agent: agent, snapshot: snapshot, store: store)
            if !adopted.isEmpty { return adopted }
            if pool.count == 1 { return pool }
        }
        if sessionIcons.isEmpty, !storeDrift.isEmpty {
            return adoptKeysFromDominantStoreDrift(storeDrift, agent: agent,
                                                   snapshot: snapshot, store: store)
        }
        return []
    }

    private static var pinnedSectionsFeatureEnabled: Bool {
        AppDefaults.store.object(forKey: "pinnedSectionsEnabled") as? Bool ?? true
    }

    /// Which pinned sections should follow a normal icon drop (non-⌘ drag).
    static func sectionUpdatesAfterIconDrag(positions: [String: Double],
                                            adopted: Set<String>,
                                            sections: [String: MenuBarSection],
                                            ignoringDrags: Set<String>) -> [(section: MenuBarSection, bundle: String)] {
        guard let arrow = positions[arrowKey] else { return [] }
        let separator = positions[separatorKey]
        var updates: [(section: MenuBarSection, bundle: String)] = []
        let placed = UserDefaultsPlacedSections().bundles
        // A key with no `bundle::` in it still owns the icon at its position:
        // the controller's resolver names the bundle from the last inventory
        // read. A key nothing resolves stays unregioned, as an agent ghost.
        var bundleByKey: [String: String] = [:]
        for key in adopted.sorted() {
            if let bundle = appBundle(of: key) {
                bundleByKey[key] = bundle
            } else if let position = positions[key],
                      let bundle = anonymousBundleResolver?(key, position, arrow, separator) {
                bundleByKey[key] = bundle
            }
        }
        for bundle in Set(bundleByKey.values).sorted() {
            // The dragged icon decides the section. A sibling closer to the
            // clock must not keep the app in the sibling's band.
            let dragged = bundleByKey.filter { $0.value == bundle }.keys
                .compactMap { positions[$0] }
            let position = dragged.min()
            guard let position else { continue }
            let newSection = section(of: position, arrow: arrow, separator: separator)
            let current = sections[bundle]
            guard PinnedDragApply.shouldApply(bundle: bundle, newSection: newSection, current: current,
                                              ignoringDrags: ignoringDrags) else { continue }
            // Settings-hidden is still intent, unless Agent shows the icon past the
            // always-hidden separator (a real drop into the third band).
            if placed.contains(bundle), let current,
               current == .hidden, newSection == .alwaysHidden,
               let separator, position <= separator + 0.001 {
                continue
            }
            updates.append((newSection, bundle))
        }
        return updates
    }

    private static var pendingPinSectionNotify = false

    /// Updates only the dragged app's pinned section from its drop. Does not
    /// reslot or rewrite other icons (that belongs on launch / ⌘-boundary drags).
    @discardableResult
    static func applyPinnedSectionsAfterIconDrag(agent: [String: Double], adopted: Set<String>) -> Bool {
        guard pinnedSectionsFeatureEnabled else { return false }
        let pinTable = UserDefaultsPinnedSections()
        let locks = UserDefaultsDragLocks().bundles
        let sectionUpdates = sectionUpdatesAfterIconDrag(positions: agent, adopted: adopted,
                                                         sections: pinTable.sections,
                                                         ignoringDrags: locks)
        guard !sectionUpdates.isEmpty else { return false }
        PinnedSectionEdits.setMany(sectionUpdates, in: pinTable, notifyEngine: false)
        pendingPinSectionNotify = true
        AppLog.publicDiagnostic(
            "MenuBarOrder: pinned sections after icon drag \(sectionUpdates.map(\.bundle).joined(separator: ","))")
        return true
    }

    /// Tell the visibility engine after MenuBarAgent has the drop (next main turn).
    static func deliverPendingPinSectionNotify() {
        guard pendingPinSectionNotify else { return }
        pendingPinSectionNotify = false
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .pinnedSectionsChanged, object: nil)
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
        keys.filter { $0 != arrowKey && $0 != separatorKey }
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

    /// Set by the controller: after a mirrored drop lands, re-zone each icon's
    /// region from MenuBarAgent's new numbers and the saved pins, so the band
    /// an icon belongs to follows the drag without waiting for a plist tick.
    static var onMirrorCommitted: (() -> Void)?

    /// Names the bundle of a MenuBarAgent key with no `bundle::` in it (the
    /// agent lost the owner): the inventory item at the key's position, or nil
    /// when nothing draws there. Arguments: key, position, arrow number,
    /// separator number. Set by the controller, which holds the arrow, the
    /// separator and the last inventory read.
    static var anonymousBundleResolver: ((String, Double, Double, Double?) -> String?)?

    /// MenuBarAgent often records the drop after the mouse goes up.
    /// Until this instant, a plist change is the drop and is kept.
    static var acceptDragUntil: TimeInterval = 0

    /// The order file changed while the mouse was still down.
    static var dragTouchedFile = false

    /// A ⌘-drag on the arrow or separator is about to land. Session motion
    /// across the band is expected, not a lone icon drop.
    static var sessionExpectsControlBoundaryAdopt = false

    /// Steady-state pull skips after a drag so it does not overwrite the drop.
    static var suppressSteadyPullUntil: TimeInterval = 0

    /// After an icon drop is saved, idle restore waits. Writing the other
    /// icons again while MenuBarAgent is still applying the drop moves them.
    static var suppressIdleRestoreUntil: TimeInterval = 0

    private static var postDragRenumberGeneration: UInt = 0

    static func noteDragEnded(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        if menuBarPressSettled { return }
        menuBarPressSettled = true
        let pointerMovedDuringPress = pressWasDrag(
            monitorMoved: menuBarPressDidMove,
            start: menuBarPressPointer ?? dragSessionPointer,
            end: menuBarReleasePointer ?? currentQuartzPointer())
        if !pointerMovedDuringPress {
            dragSessionDidMovePointer = false
            userIsDragging = false
            acceptDragUntil = 0
            endDragSession()
            _ = restoreSavedSlotsIfIdle()
            AppLog.publicDiagnostic("MenuBarOrder: click left the saved order in place")
            return
        }
        dragSessionDidMovePointer = true
        // Accessibility names the grabbed icon after mouse-up. Until then, do not
        // save whichever neighbor MenuBarAgent shifted farthest.
        deferNeighborAdoptUntil = now + 4
        let tryAdoptFromDrop = {
            guard !isMenuBarDragInProgress() else { return }
            if attemptDragRenumberFromMenuBar() {
                acceptDragUntil = 0
            }
        }
        let armAcceptWindow = {
            let opened = Date().timeIntervalSinceReferenceDate
            acceptDragUntil = opened + 6
            userIsDragging = false
            postDragRenumberGeneration &+= 1
            NotificationCenter.default.post(name: .menuBarDragEnded, object: nil)
            let generation = postDragRenumberGeneration
            DispatchQueue.main.async(execute: tryAdoptFromDrop)
            for delay in [0.06, 0.15, 0.35, 0.75, 1.5, 4.2] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    guard generation == postDragRenumberGeneration else { return }
                    guard stillAcceptingDrag(until: acceptDragUntil) else { return }
                    tryAdoptFromDrop()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.2) {
                guard generation == postDragRenumberGeneration else { return }
                guard stillAcceptingDrag(until: acceptDragUntil) else { return }
                acceptDragUntil = 0
                endDragSession()
            }
        }
        if isMenuBarDragInProgress() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: armAcceptWindow)
        } else {
            armAcceptWindow()
        }
    }

    /// MenuBarAgent or the drag session shows the drop landed.
    static func dragLooksCommitted(agent: [String: Double], store: [String: Double]) -> Bool {
        if !keysMovedSinceDragSession(in: agent).isEmpty { return true }
        if !store.isEmpty, !draggedKeys(store: store, agent: agent).isEmpty { return true }
        return false
    }

    /// True while the user is dragging in the menu bar; sync must not write yet.
    static func isMenuBarDragInProgress() -> Bool {
        userIsDragging || isPrimaryMouseButtonDown()
    }

    /// A press on Hidden Bar's own arrow or separator. That is a click, not an icon drag.
    static var controlClickInProgress = false

    /// While the primary mouse button is held, MenuBarAgent may be reordering.
    /// Do not renumber or write prefs over it (global monitors need Accessibility).
    static func isPrimaryMouseButtonDown() -> Bool {
        let readDown: () -> Bool = {
            if NSEvent.pressedMouseButtons & 1 != 0 { return true }
            return CGEventSource.buttonState(.combinedSessionState, button: CGMouseButton.left)
        }
        if Thread.isMainThread { return readDown() }
        // The drag watcher calls this about 20 times a second. CGEvent is safe
        // off the main thread; only a released button needs the AppKit check.
        if CGEventSource.buttonState(.combinedSessionState, button: CGMouseButton.left) { return true }
        var down = false
        DispatchQueue.main.sync { down = readDown() }
        return down
    }

    /// Quartz point (origin at the top-left of the main display) in a menu-bar strip.
    static func pointIsOverMenuBar(_ point: CGPoint, displayBounds: [CGRect],
                                   thickness: CGFloat = 64) -> Bool {
        displayBounds.contains { bounds in
            point.x >= bounds.minX && point.x < bounds.maxX
                && point.y >= bounds.minY && point.y < bounds.minY + thickness
        }
    }

    /// A status-item drag stays in the menu bar. A click anywhere else must not
    /// open a drag session when the position file happens to change.
    static func pointerIsOverMenuBar() -> Bool {
        guard let point = CGEvent(source: nil)?.location else { return false }
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return false }
        let bounds = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
        return pointIsOverMenuBar(point, displayBounds: bounds)
    }

    /// True when MenuBarAgent's order for apps/modules differs from prefs.
    static func hasIconOrderDrift(store: [String: Double], agent: [String: Double]) -> Bool {
        draggedKeys(store: store, agent: agent).contains { key in
            (key.hasPrefix("status:") && !key.hasSuffix("::hiddenbar_expandcollapse")
                && !key.hasSuffix("::hiddenbar_terminate"))
                || key.hasPrefix("module:")
        }
    }

    /// The one app that moved since mouse-down, before MenuBarAgent has settled.
    static func draggedBundleHint() -> String? {
        guard let agent = freshestAgentPositions(),
              let snapshot = dragSessionAgentSnapshot else { return nil }
        let moved = keysMovedSinceDragSession(in: agent)
        let appKeys = Set(moved.filter { isDragCandidateIconKey($0) })
        let store = UserDefaultsMenuBarPositions().values
        return soleDraggedBundle(appKeys: appKeys, agent: agent, snapshot: snapshot, store: store)
    }

    static func freshestAgentPositions() -> [String: Double]? {
        MenuBarTrailingPositions.loadAgent()?.values ?? MenuBarTrailingPositions.load()?.values
    }

    /// Read both MenuBarAgent sources and let `agentAfterDrag` pick the one
    /// that records the drop: the cfprefsd cache carries it first, the file
    /// carries it once flushed, and outside a session the file owns the row.
    static func agentForDragSync(store: [String: Double],
                                 plistURL: URL = MenuBarTrailingPositions.storeURL) -> [String: Double]? {
        let url = plistURL
        let file = MenuBarTrailingPositions.load(from: url).map {
            sanitizePositionTable($0.values)
        }
        let cache = MenuBarTrailingPositions.loadAgent(from: url).map {
            sanitizePositionTable($0.values)
        }
        let cleanStore = sanitizePositionTable(store)
        return agentAfterDrag(store: cleanStore, file: file, cache: cache).map { sanitizePositionTable($0) }
            ?? file ?? cache
    }

    /// Read MenuBarAgent's latest table, renumber when a drag committed, write back.
    @discardableResult
    static func attemptDragRenumberFromMenuBar() -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else {
            AppLog.publicDiagnostic("MenuBarOrder: mirror attempt blocked: drag session still open")
            return false
        }
        guard dragSessionDidMovePointer else {
            AppLog.publicDiagnostic("MenuBarOrder: mirror attempt blocked: pointer never moved")
            return false
        }
        let store = UserDefaultsMenuBarPositions().values
        guard let agent = agentForDragSync(store: store) else { return false }
        guard dragLooksCommitted(agent: agent, store: store) else {
            AppLog.publicDiagnostic("MenuBarOrder: mirror attempt blocked: agent drop not recorded")
            return false
        }
        guard dragSessionAgentSnapshot != nil || stillAcceptingDrag(until: acceptDragUntil) else {
            AppLog.publicDiagnostic("MenuBarOrder: mirror attempt blocked: accept window closed")
            return false
        }
        // MenuBarAgent keeps animating a reflow for a moment after the drop.
        // Mirror only once two consecutive reads agree, so the settled table
        // wins instead of a half-reflowed one.
        if mirrorStableAgent != agent {
            mirrorStableAgent = agent
            return false
        }
        let (_, changed) = applyMirrorFromAgent(agent: agent)
        return changed
    }

    /// Last agent table read by a mirror attempt. The next attempt mirrors only
    /// when this table is unchanged, so a settled reflow is what gets saved.
    private static var mirrorStableAgent: [String: Double]?

    /// True once a drag session's drop has been mirrored. Retries after that
    /// commit re-run the re-pin and the repairs and flip sections again, which
    /// made one drop land as two or three writes; the session owns one mirror.
    private static var mirrorCommittedSession = false

    /// After a drag lands: MenuBarAgent's settled coordinates are the truth.
    /// Copy them key for key into the store so a drag never renumbers the
    /// row. The agent's arrow/separator numbers are the new band boundaries:
    /// they save with the row, and every icon's region is re-saved against
    /// them, so an icon whose number now sits in another band belongs to that
    /// band. A control drag moves the boundary, not the icons: the icons
    /// MenuBarAgent pushed return to their saved slots and only the control
    /// and the regions change.
    @discardableResult
    static func applyMirrorFromAgent(agent: [String: Double]) -> (String?, Bool) {
        guard AppDefaults.allowsHostSideEffects else { return (nil, false) }
        guard !isMenuBarDragInProgress() else { return (nil, false) }
        guard !mirrorCommittedSession else { return (nil, false) }
        let agent = sanitizePositionTable(agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        let pins = UserDefaultsPinnedSections().sections
        let pinnedBundles = Set(pins.keys)
        var table = agent
        // The route log inside movedControlKeys names this drop for the proof.
        _ = movedControlKeys(store: storeBefore, agent: agent)
        let sessionKeys = keysKeptFromDrag(keysMovedSinceDragSession(in: agent))
            .filter { isDragCandidateIconKey($0) }
        let bundle = soleDraggedBundle(appKeys: sessionKeys, agent: agent,
                                       snapshot: dragSessionAgentSnapshot ?? agent,
                                       store: storeBefore) ?? preferredDragBundle
        // A drag copies MenuBarAgent's settled coordinates key for key: the
        // agent's own reflow is the drop the user made. A control drag is the
        // exception: its boundary is the drop, so the icons the agent pushed
        // return to their saved slots and nothing but the control moves.
        if sessionExpectsControlBoundaryAdopt || sessionIsControlDrag(agent: agent) {
            for key in table.keys where isDragCandidateIconKey(key) {
                if let saved = storeBefore[key], table[key] != saved {
                    table[key] = saved
                }
            }
        }
        // A brand-new icon parked on a huge trailing number has no saved slot
        // to restore. Give it its own hidden-band slot before the region
        // re-save, or it stays parked past the separator. This runs for every
        // drag, not only a control drag: a plain icon drag can park one too.
        let arrow = table[arrowKey] ?? agent[arrowKey] ?? storeBefore[arrowKey] ?? 0
        let separator = table[separatorKey] ?? agent[separatorKey] ?? storeBefore[separatorKey]
        var occupied = Array(table.values)
        for key in table.keys where isDragCandidateIconKey(key) {
            guard storeBefore[key] == nil,
                  let value = table[key],
                  looksLikeMacOSNewIconDrop(value) else { continue }
            occupied.removeAll { $0 == value }
            let slot = slotFirstInHiddenBand(arrow: arrow, separator: separator, positions: occupied)
            table[key] = slot
            occupied.append(slot)
        }
        var result = Result(store: table, agent: table)
        // Re-save the regions from MenuBarAgent's positions: an icon whose
        // number now sits in another band belongs to that band.
        let iconKeys = Set(result.agent.keys.filter { isDragCandidateIconKey($0) })
        let regions = sectionUpdatesAfterIconDrag(
            positions: table, adopted: iconKeys,
            sections: UserDefaultsPinnedSections().sections,
            ignoringDrags: UserDefaultsDragLocks().bundles)
        var regionsChanged = false
        if !regions.isEmpty {
            PinnedSectionEdits.setMany(regions, in: UserDefaultsPinnedSections(),
                                       notifyEngine: false)
            pendingPinSectionNotify = true
            regionsChanged = true
            AppLog.publicDiagnostic(
                "MenuBarOrder: regions after drag \(regions.map(\.bundle).joined(separator: ","))")
        }
        result.store = pruneStore(result.store, agent: result.agent, pinnedBundles: pinnedBundles,
                                  catalogFirstSeen: catalogFirstSeen())
        AppLog.publicDiagnostic(
            "MenuBarOrder: mirror drop keys=\(result.agent.count)"
                + " regions=\(regions.count)"
                + " pins=\(regionsChanged) bundle=\(bundle ?? "nil")")
        let changed = commitPositionLayout(result: result, agentBaseline: agent,
                                           storeBefore: storeBefore,
                                           successLog: "MenuBarOrder: mirrored MenuBarAgent after drag")
        // The session's drop is done once the row or the regions saved. A drop
        // that landed where the row already was still re-zones the tuck
        // regions: deliver then too, or the engine waits for the next changed
        // commit and the regions look stale (one drop used to leave the tuck
        // zones unchanged for seconds).
        guard changed || regionsChanged else { return (bundle, false) }
        mirrorCommittedSession = true
        if changed {
            suppressIdleRestoreUntil = Date().timeIntervalSinceReferenceDate + 2
        }
        deliverPendingPinSectionNotify()
        AppLog.publicDiagnostic(
            "MenuBarOrder: region refresh after drop bundle=\(bundle ?? "nil")")
        onMirrorCommitted?()
        return (bundle, changed)
    }

    static func stillAcceptingDrag(until: TimeInterval,
                                   now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> Bool {
        until > now
    }

    /// Spacing for clock-side renumbering after a control drag.
    private static let clockSideSlotStep = 10.0
    private static let clockSideSlotOrigin = 10.0

    /// MenuBarAgent defines order (each key's current number). Bands come from
    /// where the drop landed relative to arrow / separator; inside each band,
    /// icons keep that order and get 10, 20, … not crossing the next control.
    static func renumberFromAgentOrder(agent: [String: Double],
                                       sections: [String: MenuBarSection]) -> Result {
        _ = sections
        var result = Result(store: agent, agent: agent)
        guard let arrow = agent[arrowKey] else { return result }
        let separator = agent[separatorKey]
        var visible: [String] = []
        var hidden: [String] = []
        var always: [String] = []
        for (key, value) in agent {
            if key == arrowKey || key == separatorKey { continue }
            guard isPlaceableIcon(key) || key.hasPrefix("module:") else { continue }
            if value < arrow - 0.001 {
                visible.append(key)
            } else if let sep = separator, value > sep + 0.001 {
                always.append(key)
            } else if value > arrow + 0.001 {
                hidden.append(key)
            }
        }
        let byDrop = { (lhs: String, rhs: String) -> Bool in agent[lhs]! < agent[rhs]! }
        visible.sort(by: byDrop)
        hidden.sort(by: byDrop)
        always.sort(by: byDrop)
        spreadBandSlots(keys: visible, first: clockSideSlotOrigin, lastExclusive: arrow - 0.001, in: &result)
        if let sep = separator {
            spreadBandSlots(keys: hidden, first: arrow + clockSideSlotStep, lastExclusive: sep - 0.001,
                            in: &result)
            spreadSequentialSlots(keys: always, start: sep + clockSideSlotStep, in: &result)
        } else {
            spreadSequentialSlots(keys: hidden, start: arrow + clockSideSlotStep, in: &result)
        }
        return result
    }

  #if DEBUG
    /// Lets unit tests assert band math without going through MenuBarAgent.
    static func spreadBandSlotsForTests(keys: [String], first: Double, lastExclusive: Double,
                                      store: [String: Double]) -> [String: Double] {
        var result = Result(store: store, agent: store)
        spreadBandSlots(keys: keys, first: first, lastExclusive: lastExclusive, in: &result)
        return result.agent
    }
  #endif

    /// Space icons from `first`, the band's own start, using step 10 when it
    /// fits: the first icon sits at the band start, like `reslotClockSide`.
    private static func spreadBandSlots(keys: [String], first: Double, lastExclusive: Double,
                                        in result: inout Result) {
        guard !keys.isEmpty else { return }
        guard lastExclusive > first else { return }
        let span = lastExclusive - first
        let step = min(clockSideSlotStep, span / Double(keys.count + 1))
        var slot = first
        for key in keys {
            let placed = min(slot, lastExclusive - 0.001)
            result.agent[key] = placed
            result.store[key] = placed
            slot += step
        }
    }

    /// Past the separator (or past the arrow when no separator): fixed +10 steps.
    private static func spreadSequentialSlots(keys: [String], start: Double, in result: inout Result) {
        var slot = start
        for key in keys {
            result.agent[key] = slot
            result.store[key] = slot
            slot += clockSideSlotStep
        }
    }

    /// Several icons on one number look scrambled on screen. Give each icon in
    /// that stack its own slot inside its pinned section again.
    static func repairIconsSharingOneCollapsedSlot(positions: [String: Double],
                                                   sections: [String: MenuBarSection]) -> [String: Double] {
        guard let arrow = positions[arrowKey] else { return [:] }
        let separator = positions[separatorKey]
        var shared: [Double: [String]] = [:]
        for (key, value) in positions where isPlaceableIcon(key) {
            shared[value, default: []].append(key)
        }
        let collapsed = shared.filter { $0.value.count > 1 }.flatMap(\.value)
        guard !collapsed.isEmpty else { return [:] }
        var visible: [String] = []
        var hidden: [String] = []
        var always: [String] = []
        for key in collapsed.sorted() {
            guard let bundle = appBundle(of: key) else { continue }
            switch sections[bundle] ?? section(of: positions[key] ?? 0, arrow: arrow, separator: separator) {
            case .visible: visible.append(key)
            case .hidden: hidden.append(key)
            case .alwaysHidden, .forcedHidden: always.append(key)
            }
        }
        var result = Result(store: positions, agent: positions)
        spreadBandSlots(keys: visible, first: clockSideSlotOrigin, lastExclusive: arrow - 0.001, in: &result)
        if let sep = separator {
            spreadBandSlots(keys: hidden, first: arrow + clockSideSlotStep, lastExclusive: sep - 0.001,
                            in: &result)
            spreadSequentialSlots(keys: always, start: sep + clockSideSlotStep, in: &result)
        } else {
            spreadSequentialSlots(keys: hidden, start: arrow + clockSideSlotStep, in: &result)
        }
        let collapsedSet = Set(collapsed)
        var updates: [String: Double] = [:]
        for key in collapsedSet {
            guard let slot = result.agent[key], positions[key] != slot else { continue }
            updates[key] = slot
        }
        return updates
    }

    /// After an icon drag: sole-icon adopt only.
    /// Invariants: do not renumber bands, do not `placing` other apps, do not
    /// notify the visibility engine until MenuBarAgent has the drop position.
    @discardableResult
    static func applyDragAdoptFromAgent(agent: [String: Double]) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        guard !soloDragAdoptCommitted else { return false }
        let agent = sanitizePositionTable(agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        let pins = UserDefaultsPinnedSections().sections
        let pinnedBundles = Set(pins.keys)
        let adopted = adoptKeysForDrag(store: storeBefore, agent: agent)
        guard !adopted.isEmpty else {
            if Date().timeIntervalSinceReferenceDate < deferNeighborAdoptUntil { return false }
            let session = keysKeptFromDrag(keysMovedSinceDragSession(in: agent)).filter {
                isDragCandidateIconKey($0)
            }
            let drift = draggedKeys(store: storeBefore, agent: agent).filter { isDragCandidateIconKey($0) }
            AppLog.publicDiagnostic(
                "MenuBarOrder: drag adopt skipped (session=\(session.count) storeDrift=\(drift.count))")
            return false
        }
        let bundleHint = Set(adopted.compactMap { appBundle(of: $0) })
        AppLog.publicDiagnostic(
            "MenuBarOrder: adopt \(adopted.count) key(s) bundle=\(bundleHint.sorted().joined(separator: ","))")
        // MenuBarAgent nudges the arrow and separator while an icon is dragged.
        // Saving that nudge moves the section boundary and reorders the bar.
        var store = keepingDragged(storeBefore, agent: agent, keys: adopted)
        let pinChanged = applyPinnedSectionsAfterIconDrag(agent: agent, adopted: adopted)
        store = pruneStore(store, agent: agent, pinnedBundles: pinnedBundles,
                           catalogFirstSeen: catalogFirstSeen())
        var updates = agentWritesAfterKeepDrag(store: store, agent: agent,
                                              storeBefore: storeBefore, adopted: adopted)
        // Neighbors MenuBarAgent moved during this drag go back to their saved slots.
        for (key, value) in savedSlotsOfUndraggedIcons(store: storeBefore, agent: agent, except: adopted) {
            updates[key] = value
            store[key] = value
        }
        let positionChanged = store != storeBefore || !updates.isEmpty
        guard positionChanged || pinChanged else {
            AppLog.publicDiagnostic("MenuBarOrder: adopt unchanged (store already matches)")
            return false
        }
        if positionChanged {
            defaults.values = store
            if !updates.isEmpty {
                do {
                    try MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
                } catch {
                    AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
                    pendingPinSectionNotify = false
                    return false
                }
            }
            suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
            suppressIdleRestoreUntil = Date().timeIntervalSinceReferenceDate + 2
            let written = updates.keys.sorted().joined(separator: ",")
            AppLog.publicDiagnostic("MenuBarOrder: kept the icon the drag moved (\(updates.count) MenuBarAgent keys) \(written)")
        }
        soloDragAdoptCommitted = true
        deliverPendingPinSectionNotify()
        return true
    }

    /// Launch / tests: read MenuBarAgent's order, renumber, write prefs and agent.
    @discardableResult
    static func applyDragRenumberFromAgent(agent: [String: Double]) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isPrimaryMouseButtonDown() else { return false }
        let agent = sanitizePositionTable(agent)
        logMenuBarPositions("positions after drop (MenuBarAgent)", positions: agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = defaults.values
        let pins = UserDefaultsPinnedSections().sections
        let pinnedBundles = Set(pins.keys)
        var result = renumberFromAgentOrder(agent: agent, sections: pins)
        result.store = pruneStore(result.store, agent: result.agent, pinnedBundles: pinnedBundles,
                                  catalogFirstSeen: catalogFirstSeen())
        return commitPositionLayout(result: result, agentBaseline: agent, storeBefore: storeBefore,
                                    successLog: "MenuBarOrder: renumbered from MenuBarAgent after drag")
    }

    /// When solo adopt could not run, keep the one icon this drag moved.
    /// A slot that did not move in this session is not a drag, and a second
    /// icon that moved less stays where it was saved.
    @discardableResult
    static func syncIconDriftFromAgent(agent: [String: Double]) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        guard dragSessionDidMovePointer else { return false }
        guard let snapshot = dragSessionAgentSnapshot else { return false }
        let agent = sanitizePositionTable(agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        let drift = Set(draggedKeys(store: storeBefore, agent: agent).filter { isDragCandidateIconKey($0) })
        let moved = keysKeptFromDrag(keysMovedSinceDragSession(in: agent))
        let allowed = drift.intersection(moved)
        guard !allowed.isEmpty else { return false }
        let ranked = allowed.map { key -> (String, Double) in
            let now = agent[key] ?? 0
            let was = snapshot[key] ?? now
            return (key, abs(now - was))
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0 < rhs.0
        }
        guard let best = ranked.first, best.1 > 0.5 else { return false }
        if ranked.count > 1, ranked[1].1 > 0.5, best.1 < ranked[1].1 * 2 {
            AppLog.publicDiagnostic(
                "MenuBarOrder: icon drift sync skipped (\(ranked.count) keys moved together)")
            return false
        }
        let keys: Set<String> = [best.0]
        let store = keepingDragged(storeBefore, agent: agent, keys: keys)
        guard store != storeBefore else { return false }
        defaults.values = store
        suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicDiagnostic("MenuBarOrder: synced the dragged icon from MenuBarAgent")
        return true
    }

    /// Saved slots of icons the current drag did not move. MenuBarAgent may
    /// have shifted them; they go back.
    static func savedSlotsOfUndraggedIcons(store: [String: Double], agent: [String: Double],
                                           except: Set<String>) -> [String: Double] {
        var updates: [String: Double] = [:]
        for (key, value) in store where !except.contains(key) {
            let isControl = key == arrowKey || key == separatorKey
            guard isControl || isPlaceableIcon(key) || key.hasPrefix("module:") else { continue }
            guard let live = agent[key], live != value else { continue }
            updates[key] = value
        }
        return updates
    }

    /// Put saved slots back when MenuBarAgent moved an icon and no drag is
    /// being accepted. The dragged icon is saved before this runs.
    @discardableResult
    static func restoreSavedSlotsIfIdle(plistURL: URL = MenuBarTrailingPositions.storeURL) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        guard !stillAcceptingDrag(until: acceptDragUntil) else { return false }
        guard Date().timeIntervalSinceReferenceDate >= suppressIdleRestoreUntil else { return false }
        let store = sanitizePositionTable(UserDefaultsMenuBarPositions().values)
        guard !store.isEmpty,
              let raw = MenuBarTrailingPositions.loadAgent(from: plistURL)?.values else { return false }
        let agent = sanitizePositionTable(raw)
        let updates = savedSlotsToRestore(store: store, agent: agent)
        guard !updates.isEmpty else { return false }
        do {
            try MenuBarTrailingPositions.writeAgentUpdates(updates, to: plistURL)
        } catch {
            AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
            return false
        }
        let names = updates.keys.map { appBundle(of: $0) ?? $0 }.sorted()
        AppLog.publicDiagnostic(
            "MenuBarOrder: restored saved slots of icons that were not dragged"
                + " keys=\(names.prefix(6).joined(separator: ","))"
                + (names.count > 6 ? " +\(names.count - 6)" : ""))
        return true
    }

    /// Pinned apps whose slots in MenuBarAgent no longer match their saved section.
    @discardableResult
    static func reconcilePinnedIconsFromAgent(agent: [String: Double]) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        let agent = sanitizePositionTable(agent)
        guard pinnedSectionsFeatureEnabled else { return false }
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        let aligned = finishPinnedStoreLight(store: storeBefore, agent: agent)
        let updates = agentUpdates(desired: aligned.agent, current: agent)
        guard aligned.store != storeBefore || !updates.isEmpty else { return false }
        logMenuBarPositions("positions after pinned reconcile (store)", positions: aligned.store)
        defaults.values = aligned.store
        if !updates.isEmpty {
            do {
                try MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
            } catch {
                AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
                return false
            }
        }
        suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicDiagnostic("MenuBarOrder: reconciled pinned icons (\(updates.count) MenuBarAgent keys)")
        return true
    }

    /// After the arrow or separator moved: adopt control slot(s), then put any
    /// misplaced pinned icon back into its saved section in MenuBarAgent.
    @discardableResult
    static func applyControlDropFromAgent(agent: [String: Double],
                                          movedControls: Set<String>) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        guard !movedControls.isEmpty else { return false }
        let agent = sanitizePositionTable(agent)
        logMenuBarPositions("positions after control drop (MenuBarAgent)", positions: agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        var store = storeBefore
        for key in movedControls where agent[key] != nil {
            store[key] = agent[key]!
        }
        let iconDrift = Set(draggedKeys(store: store, agent: agent).filter { isDragCandidateIconKey($0) })
        store = keepingDragged(store, agent: agent, keys: iconDrift)
        let aligned = finishPinnedStoreLight(store: store, agent: agent)
        store = aligned.store
        let updates = agentUpdates(desired: aligned.agent, current: agent)
        guard store != storeBefore || !updates.isEmpty else {
            AppLog.publicDiagnostic("MenuBarOrder: control drop unchanged")
            return false
        }
        logMenuBarPositions("positions after control drop (store)", positions: store)
        defaults.values = store
        if !updates.isEmpty {
            do {
                try MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
            } catch {
                AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
                return false
            }
        }
        suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicDiagnostic("MenuBarOrder: kept control drop (\(updates.count) MenuBarAgent keys)")
        return true
    }

    /// After the arrow or separator moved: save the control the user dragged.
    /// Other icons keep their saved slots and their sections. An icon the new
    /// boundary left outside its section moves back into that section.
    static func storeAfterControlMove(store: [String: Double],
                                      agent: [String: Double],
                                      movedControls: Set<String>,
                                      sections: [String: MenuBarSection]) -> [String: Double] {
        var next = store
        for key in movedControls where key == arrowKey || key == separatorKey {
            if let value = agent[key] { next[key] = value }
        }
        let corrections = slotsOutsideTheirSection(positions: next, sections: sections)
        for (key, slot) in corrections { next[key] = slot }
        return next
    }

    /// After the arrow or separator moved: save that control, keep every other
    /// icon's saved slot, and put back any icon the new boundary left outside
    /// its section. Pins of apps the user did not drag stay as they are.
    @discardableResult
    static func applyControlMirrorFromAgent(agent: [String: Double],
                                            movedControls: Set<String>) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        guard !movedControls.isEmpty else { return false }
        let agent = sanitizePositionTable(agent)
        logMenuBarPositions("positions after control drop (MenuBarAgent)", positions: agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        let pins = UserDefaultsPinnedSections().sections
        let store = storeAfterControlMove(store: storeBefore, agent: agent,
                                          movedControls: movedControls, sections: pins)
        var updates: [String: Double] = [:]
        for (key, value) in store where !movedControls.contains(key) {
            guard let live = agent[key], live != value else { continue }
            updates[key] = value
        }
        guard store != storeBefore || !updates.isEmpty else {
            AppLog.publicDiagnostic("MenuBarOrder: control move unchanged")
            return false
        }
        logMenuBarPositions("positions after control move (store)", positions: store)
        defaults.values = store
        if !updates.isEmpty {
            do {
                try MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
            } catch {
                AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
                return false
            }
        }
        soloDragAdoptCommitted = true
        suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicDiagnostic("MenuBarOrder: kept the dragged control and the other icons")
        return true
    }

  #if DEBUG
    static func controlMirrorStoreForTests(store: [String: Double], agent: [String: Double]) -> [String: Double] {
        syncStoreMirroringAgent(store: store, agent: agent)
    }

    static func controlDropStoreForTests(store: [String: Double], agent: [String: Double],
                                         movedControls: Set<String>) -> [String: Double] {
        var result = store
        for key in movedControls where agent[key] != nil {
            result[key] = agent[key]!
        }
        return result
    }
  #endif

    /// After the arrow or separator moved: keep the drop, reslot each band, write.
    @discardableResult
    static func applyControlRelayoutFromAgent(agent: [String: Double],
                                              movedControls: Set<String>) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        guard !movedControls.isEmpty else { return false }
        let agent = sanitizePositionTable(agent)
        logMenuBarPositions("positions after control drop (MenuBarAgent)", positions: agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        let pins = UserDefaultsPinnedSections().sections
        let pinnedBundles = Set(pins.keys)
        var result = controlRelayoutResult(store: storeBefore, agent: agent, sections: pins,
                                           movedControls: movedControls)
        result.store = pruneStore(result.store, agent: result.agent, pinnedBundles: pinnedBundles,
                                  catalogFirstSeen: catalogFirstSeen())
        return commitPositionLayout(result: result, agentBaseline: agent, storeBefore: storeBefore,
                                    successLog: "MenuBarOrder: relayout controls from MenuBarAgent after drag")
    }

    @discardableResult
    private static func commitPositionLayout(result: Result, agentBaseline: [String: Double],
                                             storeBefore: [String: Double],
                                             successLog: StaticString) -> Bool {
        let updates = agentUpdates(desired: result.agent, current: agentBaseline)
        guard result.store != storeBefore || !updates.isEmpty else {
            AppLog.publicDiagnostic("MenuBarOrder: renumber unchanged (agent already matches rules)")
            return false
        }
        logMenuBarPositions("positions after renumber (write)", positions: result.agent)
        UserDefaultsMenuBarPositions().values = result.store
        if !updates.isEmpty {
            do {
                try MenuBarTrailingPositions.writeAgentUpdates(updates, to: MenuBarTrailingPositions.storeURL)
            } catch {
                AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
                return false
            }
        }
        suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicLine(successLog)
        return true
    }

    /// Lays the bar out again after the arrow or separator moved: pins decide
    /// which section each icon belongs in; controls sit on section edges; icons
    /// clock-side of each moved control get fresh consecutive numbers.
    static func controlRelayoutResult(store: [String: Double], agent: [String: Double],
                                      sections: [String: MenuBarSection],
                                      movedControls: Set<String>) -> Result {
        var result = merge(store: store, agent: agent, storeWinsKnownKeys: false, sections: sections)
        if let value = agent[arrowKey] {
            result.agent[arrowKey] = value
            result.store[arrowKey] = value
        }
        if let value = agent[separatorKey] {
            result.agent[separatorKey] = value
            result.store[separatorKey] = value
        }
        placeControls(on: &result, sections: sections)
        // The drop from MenuBarAgent beats `rightEdgeSlot` snapping for dragged controls.
        if movedControls.contains(arrowKey), let value = agent[arrowKey] {
            result.agent[arrowKey] = value
            result.store[arrowKey] = value
        }
        if movedControls.contains(separatorKey), let value = agent[separatorKey] {
            result.agent[separatorKey] = value
            result.store[separatorKey] = value
        }
        if movedControls.contains(arrowKey) {
            // A hidden pin the arrow move left on the clock side goes back
            // past the arrow first; then the icons still on the clock side
            // get fresh 10, 20, … slots in their order.
            for (key, slot) in hiddenPinSlotsOnTheVisibleSide(positions: result.agent, sections: sections) {
                result.agent[key] = slot
                result.store[key] = slot
            }
            reslotClockSide(of: arrowKey, in: &result)
        }
        if movedControls.contains(separatorKey) {
            if result.agent[arrowKey] != nil {
                reslotClockSide(of: arrowKey, in: &result)
            }
            reslotHiddenClockSide(of: separatorKey, in: &result, sections: sections)
            reslotAlwaysHiddenPast(of: separatorKey, in: &result, sections: sections)
        }
        return result
    }

    /// Which controls differ between the saved table and MenuBarAgent.
    static func controlsMovedBetween(store: [String: Double], agent: [String: Double]) -> Set<String> {
        var moved: Set<String> = []
        if let value = agent[arrowKey], store[arrowKey].map({ abs($0 - value) > 0.5 }) ?? true {
            moved.insert(arrowKey)
        }
        if let value = agent[separatorKey], store[separatorKey].map({ abs($0 - value) > 0.5 }) ?? true {
            moved.insert(separatorKey)
        }
        return moved
    }

    /// True when a control moved during the session and no icon drag was
    /// named: the separator or the arrow was the drop, and any icon move is
    /// MenuBarAgent's reflow around the moving boundary, not a second drag.
    private static func sessionIsControlDrag(agent: [String: Double]) -> Bool {
        guard let snapshot = dragSessionAgentSnapshot else { return false }
        guard preferredDragBundle == nil else { return false }
        return [arrowKey, separatorKey].contains { agent[$0] != snapshot[$0] }
    }

    /// Arrow or always-hidden separator the user dragged. An icon drag that
    /// also shifts the separator is still an icon drag: saving that shift
    /// rewrites the other icons.
    static func movedControlKeys(store: [String: Double], agent: [String: Double]) -> Set<String> {
        _ = store
        guard let snapshot = dragSessionAgentSnapshot else { return [] }
        let sessionIcons = sessionIconMoves(in: agent)
        var controlMoves: Set<String> = []
        for key in [arrowKey, separatorKey] where agent[key] != snapshot[key] {
            controlMoves.insert(key)
        }
        let movedBundles = Set(sessionIcons.compactMap { appBundle(of: $0) })
        let iconDelta = sessionIcons.map { key -> Double in
            abs((agent[key] ?? 0) - (snapshot[key] ?? agent[key] ?? 0))
        }.max() ?? 0
        AppLog.publicDiagnostic(
            "MenuBarOrder: route controls=\(controlMoves.sorted().joined(separator: "+"))"
                + " expects=\(sessionExpectsControlBoundaryAdopt)"
                + " bundle=\(preferredDragBundle ?? "nil")"
                + " icons=\(sessionIcons.count) bundles=\(movedBundles.count)"
                + " delta=\(iconDelta)")
        guard !controlMoves.isEmpty else { return [] }
        if sessionExpectsControlBoundaryAdopt { return controlMoves }
        // The press started on an app icon. A separator shift is MenuBarAgent's nudge.
        if preferredDragBundle != nil { return [] }
        if movedBundles.count > 1 { return [] }
        // A couple of points is the control's nudge. Anything larger is the
        // icon the user dropped, even when the separator moved farther.
        if iconDelta <= iconNudgeBesideControlDrag { return controlMoves }
        return []
    }

    /// Every icon strictly clock-side of `control` keeps its order but gets
    /// 10, 20, 30, … up to the control.
    private static func reslotClockSide(of control: String, in result: inout Result) {
        guard let edge = result.agent[control] else { return }
        let keys = result.agent.keys.filter { key in
            guard key != arrowKey, key != separatorKey else { return false }
            guard let value = result.agent[key], value < edge - 0.001 else { return false }
            return isPlaceableIcon(key) || key.hasPrefix("module:")
        }.sorted { result.agent[$0]! < result.agent[$1]! }
        var slot = clockSideSlotOrigin
        for key in keys {
            result.agent[key] = slot
            result.store[key] = slot
            slot += clockSideSlotStep
        }
    }

    /// Always-hidden icons past the separator, in order.
    private static func reslotAlwaysHiddenPast(of separator: String, in result: inout Result,
                                               sections: [String: MenuBarSection]) {
        guard let edge = result.agent[separator] else { return }
        let arrow = result.agent[arrowKey]
        let keys = result.agent.keys.filter { key in
            guard isPlaceableIcon(key), let value = result.agent[key] else { return false }
            guard let bundle = appBundle(of: key) else { return false }
            if let pinned = sections[bundle], pinned == .alwaysHidden || pinned == .forcedHidden {
                return true
            }
            return value > edge + 0.001
                && section(of: value, arrow: arrow, separator: edge) == .alwaysHidden
        }.sorted { result.agent[$0]! < result.agent[$1]! }
        var slot = edge + clockSideSlotStep
        for key in keys {
            result.agent[key] = slot
            result.store[key] = slot
            slot += clockSideSlotStep
        }
    }

    /// Hidden icons between the arrow and separator, in order, past the arrow.
    private static func reslotHiddenClockSide(of separator: String, in result: inout Result,
                                              sections: [String: MenuBarSection]) {
        guard let hiddenEdge = result.agent[separator],
              let arrow = result.agent[arrowKey] else { return }
        let keys = result.agent.keys.filter { key in
            guard isPlaceableIcon(key), let value = result.agent[key] else { return false }
            if let bundle = appBundle(of: key), let pinned = sections[bundle],
               pinned == .alwaysHidden || pinned == .forcedHidden {
                return false
            }
            return value > arrow + 0.001 && value < hiddenEdge - 0.001
        }.sorted { result.agent[$0]! < result.agent[$1]! }
        var slot = arrow + clockSideSlotStep
        for key in keys {
            result.agent[key] = slot
            result.store[key] = slot
            slot += clockSideSlotStep
        }
    }

    /// Hidden band when the always-hidden separator is off: past the arrow in order.
    private static func reslotHiddenPastArrow(in result: inout Result) {
        guard let arrow = result.agent[arrowKey] else { return }
        let keys = result.agent.keys.filter { key in
            guard isPlaceableIcon(key), let value = result.agent[key] else { return false }
            return value > arrow + 0.001
        }.sorted { result.agent[$0]! < result.agent[$1]! }
        var slot = arrow + clockSideSlotStep
        for key in keys {
            result.agent[key] = slot
            result.store[key] = slot
            slot += clockSideSlotStep
        }
    }

    @discardableResult
    static func relayoutAfterControlBoundaryMove(agent: [String: Double],
                                               movedControls: Set<String> = [arrowKey, separatorKey]) -> Bool {
        applyControlRelayoutFromAgent(agent: agent, movedControls: movedControls)
    }

    static func relayoutAfterControlBoundaryMoveFromAgent() {
        let store = UserDefaultsMenuBarPositions().values
        guard let agent = agentForDragSync(store: store) else { return }
        _ = applyMirrorFromAgent(agent: agent)
    }

    /// After a drag: adopt MenuBarAgent's drop, renumber, write back.
    static func keepDraggedPositions() -> (bundle: String?, changed: Bool) {
        guard !isMenuBarDragInProgress() else { return (nil, false) }
        guard dragSessionDidMovePointer else { return (nil, false) }
        let storeBefore = UserDefaultsMenuBarPositions().values
        guard let agent = agentForDragSync(store: storeBefore) else { return (nil, false) }
        let sessionKeys = keysMovedSinceDragSession(in: agent)
        let movedAppKeys = Set(keysKeptFromDrag(sessionKeys).filter { isDragCandidateIconKey($0) })
        let adopted = keysAdoptedFromDrag(movedAppKeys, agent: agent,
                                          snapshot: dragSessionAgentSnapshot, store: storeBefore)
        guard dragLooksCommitted(agent: agent, store: storeBefore) else { return (nil, false) }
        let (_, changed) = applyMirrorFromAgent(agent: agent)
        let bundles = Set(adopted.compactMap { appBundle(of: $0) })
        return (bundles.count == 1 ? bundles.first : nil, changed)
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
            && !key.hasPrefix(legacyAutosavePrefix)
            && !key.hasSuffix("::hiddenbar_expandcollapse")
            && !key.hasSuffix("::hiddenbar_terminate")
    }

    /// Clock → away from clock (smaller TrailingItemPreferredPositions first).
    /// One row per icon so Console does not truncate the table.
    static func logMenuBarPositions(_ label: String, positions: [String: Double]) {
        guard !positions.isEmpty else {
            AppLog.publicDiagnostic("MenuBarOrder: \(label) (empty)")
            return
        }
        let sorted = positions.sorted { $0.value < $1.value }
        let total = sorted.count
        AppLog.publicDiagnostic("MenuBarOrder: \(label) begin count=\(total)")
        for (index, item) in sorted.enumerated() {
            let ordinal = String(format: "[%03d/%03d]", index + 1, total)
            let slot = positionLogSlot(item.value)
            let name = positionLogLabel(item.key)
            AppLog.publicDiagnostic("MenuBarOrder: \(label) \(ordinal) slot=\(slot) \(name) key=\(item.key)")
        }
        AppLog.publicDiagnostic("MenuBarOrder: \(label) end count=\(total)")
    }

    private static func positionLogLabel(_ key: String) -> String {
        if key == arrowKey { return "arrow" }
        if key == separatorKey { return "alwaysHiddenSep" }
        if let bundle = appBundle(of: key) {
            if let suffix = key.split(separator: ":").last, suffix != "Item-0" {
                return "\(bundle)::\(suffix)"
            }
            return bundle
        }
        if key.hasPrefix("module:") {
            return String(key.dropFirst("module:".count))
        }
        return key
    }

    private static func positionLogSlot(_ value: Double) -> String {
        let rounded = value.rounded()
        if abs(value - rounded) < 0.05 { return String(Int(rounded)) }
        return String(format: "%.1f", value)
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
        // A bar we already saved gets each newcomer in the hidden band.
        // An unsaved bar with several icons keeps MenuBarAgent's own slots.
        let storeHasIcons = store.keys.contains { isPlaceableIcon($0) }
        let keepAgentOrder = !storeHasIcons && newKeys.count > 1
        var occupied = nextAgent.filter { !newKeys.contains($0.key) }.map(\.value)
        for key in newKeys {
            let placedBase = occupied
            let sep = nextAgent[separatorKey] ?? nextStore[separatorKey]
            let section = appBundle(of: key).flatMap { sections[$0] }
            let agentSlot = agent[key]
            let value: Double
            if let arrow {
                switch section {
                case .visible:
                    if let agentSlot, isReliableAgentSlot(agentSlot), !looksLikeMacOSNewIconDrop(agentSlot),
                       agentSlot < arrow - 0.001 {
                        value = agentSlot
                    } else {
                        value = slotRightOfArrow(arrow: arrow, positions: placedBase)
                    }
                case .alwaysHidden, .forcedHidden:
                    if let agentSlot, isReliableAgentSlot(agentSlot), !looksLikeMacOSNewIconDrop(agentSlot) {
                        value = agentSlot
                    } else {
                        value = slotPast(sep ?? arrow, positions: placedBase)
                    }
                case .hidden, .none:
                    if keepAgentOrder, let agentSlot, isReliableAgentSlot(agentSlot),
                       !looksLikeMacOSNewIconDrop(agentSlot), agentSlot >= controlSlotFloor {
                        value = agentSlot
                    } else {
                        value = slotFirstInHiddenBand(arrow: arrow, separator: sep, positions: placedBase)
                    }
                }
            } else {
                value = agentSlot ?? 0
            }
            nextAgent[key] = value
            nextStore[key] = value
            occupied.append(value)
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

    /// A hidden pin sitting on the clock side of the arrow is on the visible
    /// side. Move only that icon into the hidden band. The arrow and every
    /// other icon stay. Smaller saved numbers stay closer to the arrow.
    static func hiddenPinSlotsOnTheVisibleSide(positions: [String: Double],
                                               sections: [String: MenuBarSection]) -> [String: Double] {
        guard let arrow = positions[arrowKey] else { return [:] }
        let separator = positions[separatorKey]
        let misplaced = positions.filter { key, value in
            guard isPlaceableIcon(key), value < arrow - 0.001,
                  let bundle = appBundle(of: key),
                  sections[bundle] == .hidden else { return false }
            return true
        }.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }
        guard !misplaced.isEmpty else { return [:] }
        var occupied = Array(positions.values)
        var updates: [String: Double] = [:]
        let ceiling = separator.map { $0 - 0.001 } ?? (arrow + 50_000)
        for (key, _) in misplaced {
            var slot = slotFirstInHiddenBand(arrow: arrow, separator: separator, positions: occupied)
            while occupied.contains(where: { abs($0 - slot) < 0.01 }) {
                slot += 1
            }
            if slot >= ceiling {
                slot = arrow + 1
                while occupied.contains(where: { abs($0 - slot) < 0.01 }) || slot >= ceiling {
                    slot += 0.25
                    if slot >= ceiling { break }
                }
            }
            updates[key] = slot
            occupied.append(slot)
        }
        return updates
    }

    /// An icon whose saved slot sits outside its section moves back into that
    /// section. Icons already inside their section stay, and so do the arrow
    /// and the separator. A slot shared by several icons is a parked stack,
    /// not one icon that left its section.
    static func slotsOutsideTheirSection(positions: [String: Double],
                                         sections: [String: MenuBarSection]) -> [String: Double] {
        guard let arrow = positions[arrowKey] else { return [:] }
        let separator = positions[separatorKey]
        var shared: [Double: Int] = [:]
        for value in positions.values { shared[value, default: 0] += 1 }
        var hidden: [(key: String, value: Double)] = []
        var visible: [(key: String, value: Double)] = []
        var always: [(key: String, value: Double)] = []
        for (key, value) in positions {
            guard isPlaceableIcon(key), shared[value] == 1 else { continue }
            guard let bundle = appBundle(of: key), let pin = sections[bundle] else { continue }
            let observed = section(of: value, arrow: arrow, separator: separator)
            guard !pinnedSectionMatches(pin, observed: observed) else { continue }
            switch pin {
            case .hidden: hidden.append((key, value))
            case .visible: visible.append((key, value))
            case .alwaysHidden, .forcedHidden: always.append((key, value))
            }
        }
        guard !hidden.isEmpty || !visible.isEmpty || !always.isEmpty else { return [:] }
        let bySavedOrder: ((key: String, value: Double), (key: String, value: Double)) -> Bool = { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.key < rhs.key
        }
        hidden.sort(by: bySavedOrder)
        visible.sort(by: bySavedOrder)
        always.sort(by: bySavedOrder)
        var occupied = Array(positions.values)
        var updates: [String: Double] = [:]
        func place(_ items: [(key: String, value: Double)], slot: ([Double]) -> Double,
                   fits: (Double) -> Bool, fallback: Double, step: Double) {
            for item in items {
                var next = slot(occupied)
                if !fits(next) { next = fallback }
                var steps = 0
                while steps < 400 && (occupied.contains(where: { abs($0 - next) < 0.01 }) || !fits(next)) {
                    next += step
                    if !fits(next) { next = fallback + Double(steps) * 0.25 * (step < 0 ? -1 : 1) }
                    steps += 1
                }
                updates[item.key] = next
                occupied.append(next)
            }
        }
        let hiddenCeiling = separator.map { $0 - 0.001 } ?? (arrow + 50_000)
        place(hidden,
              slot: { slotFirstInHiddenBand(arrow: arrow, separator: separator, positions: $0) },
              fits: { $0 > arrow + 0.001 && $0 < hiddenCeiling },
              fallback: arrow + 1, step: 1)
        place(visible,
              slot: { slotRightOfArrow(arrow: arrow, positions: $0) },
              fits: { $0 < arrow - 0.001 },
              fallback: arrow - 1, step: -1)
        let alwaysEdge = separator ?? arrow
        place(always,
              slot: { slotPast(alwaysEdge, positions: $0) },
              fits: { $0 > alwaysEdge + 0.001 },
              fallback: alwaysEdge + 1, step: 1)
        if !updates.isEmpty {
            let detail = updates.keys.sorted().map { key -> String in
                let old = positions[key].map { String(format: "%.1f", $0) } ?? "?"
                let next = String(format: "%.1f", updates[key] ?? 0)
                return "\(positionLogLabel(key)) \(old)->\(next)"
            }.joined(separator: ",")
            AppLog.publicDiagnostic("MenuBarOrder: section corrections \(updates.count): \(detail)")
        }
        return updates
    }

    /// First number in the hidden band: the gap immediately past the arrow,
    /// beside the hidden-section control. A full step when that gap is open;
    /// otherwise halfway to the icon already sitting against the arrow.
    static func slotFirstInHiddenBand(arrow: Double, separator: Double?,
                                      positions: [Double]) -> Double {
        let ceiling = separator.map { $0 - 0.001 } ?? (arrow + 50_000)
        let past = positions.filter { $0 > arrow + 0.5 && $0 < ceiling }.sorted()
        guard let nearest = past.first else {
            let slot = arrow + clockSideSlotStep
            return slot < ceiling ? slot : arrow + 1
        }
        let gap = nearest - arrow
        // A full step past the arrow when that gap is open. A tighter crack
        // (a system module parked against the control) is not a hidden slot:
        // macOS draws that icon on the visible side of the arrow.
        if gap > clockSideSlotStep + 0.5 {
            return arrow + clockSideSlotStep
        }
        if let beyond = past.first(where: { $0 > nearest + 0.5 }) {
            let stepped = nearest + clockSideSlotStep
            if stepped < beyond - 0.5 { return stepped }
            return nearest + (beyond - nearest) / 2
        }
        return nearest + clockSideSlotStep
    }

    /// Status icons MenuBarAgent parked on system-module numbers (0, or under 20).
    /// Those are not a placement. An icon that already has a section goes back
    /// into that section. A first appearance, with no section yet, sits beside
    /// the hidden control.
    static func rehomeIconsWithoutARealSlot(_ positions: [String: Double],
                                            sections: [String: MenuBarSection] = [:]) -> [String: Double] {
        guard let arrow = positions[arrowKey] else { return positions }
        let separator = positions[separatorKey]
        var next = positions
        var occupied = Array(positions.values)
        let parked = positions.keys.filter { key in
            guard isPlaceableIcon(key) else { return false }
            let slot = positions[key] ?? 0
            if slot == 0 {
                return appBundle(of: key).flatMap { sections[$0] } == nil
            }
            return isModuleParkedSlot(slot)
        }.sorted()
        for key in parked {
            let section = appBundle(of: key).flatMap { sections[$0] }
            let slot: Double
            switch section {
            case .visible:
                slot = slotRightOfArrow(arrow: arrow, positions: occupied)
            case .alwaysHidden, .forcedHidden:
                slot = slotPast(separator ?? arrow, positions: occupied)
            case .hidden, .none:
                slot = slotFirstInHiddenBand(arrow: arrow, separator: separator, positions: occupied)
            }
            next[key] = slot
            occupied.append(slot)
        }
        return next
    }

    /// Move icons sitting on module-sized numbers back into the section they
    /// already have. Only an icon with no section yet is pinned hidden.
    @discardableResult
    static func applyRehomeBesideHiddenControl(_ result: inout Result) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        let pins = UserDefaultsPinnedSections().sections
        let parked = Set(result.store.keys).union(result.agent.keys).filter { key in
            guard isPlaceableIcon(key) else { return false }
            let store = result.store[key] ?? 20
            let agent = result.agent[key] ?? 20
            let section = appBundle(of: key).flatMap { pins[$0] }
            if store == 0 || agent == 0 { return section == nil }
            return isModuleParkedSlot(store) || isModuleParkedSlot(agent)
        }
        let before = result.store.merging(result.agent) { store, agent in
            if agent == 0 { return 0 }
            if isModuleParkedSlot(agent), store >= 20 { return store }
            return agent
        }
        let rehomed = rehomeIconsWithoutARealSlot(before, sections: pins)
        guard rehomed != result.agent || rehomed != result.store || !parked.isEmpty else { return false }
        result.agent = rehomed
        result.store = rehomed
        var nextPins = pins
        var added = false
        for key in parked {
            guard let bundle = appBundle(of: key), nextPins[bundle] == nil else { continue }
            nextPins[bundle] = .hidden
            added = true
        }
        if added {
            UserDefaultsPinnedSections().sections = nextPins
        }
        return true
    }

    /// MenuBarAgent gained icon keys while Hidden Bar was running.
    @discardableResult
    static func tryApplyNewIconsFromAgent(_ agent: [String: Double],
                                          plistURL: URL = MenuBarTrailingPositions.storeURL) -> Bool {
        guard !agentIconKeysMissingFromStore(agent: agent,
                                             store: sanitizePositionTable(
                                                UserDefaultsMenuBarPositions().values)).isEmpty else {
            return false
        }
        return applyNewIconsFromAgent(agent: agent, plistURL: plistURL)
    }

    static func agentIconKeysMissingFromStore(agent: [String: Double],
                                            store: [String: Double]) -> Set<String> {
        Set(agent.keys.filter { isPlaceableIcon($0) && store[$0] == nil })
    }

    /// MenuBarAgent registered a new icon: slot it in the hidden band, write prefs and agent.
    @discardableResult
    static func applyNewIconsFromAgent(agent: [String: Double],
                                       plistURL: URL = MenuBarTrailingPositions.storeURL) -> Bool {
        guard AppDefaults.allowsHostSideEffects else { return false }
        guard !isMenuBarDragInProgress() else { return false }
        let agent = sanitizePositionTable(agent)
        let defaults = UserDefaultsMenuBarPositions()
        let storeBefore = sanitizePositionTable(defaults.values)
        guard !agentIconKeysMissingFromStore(agent: agent, store: storeBefore).isEmpty else {
            return false
        }
        let pinTable = UserDefaultsPinnedSections()
        let pinnedBundles = Set(pinTable.sections.keys)
        var result = pull(store: storeBefore, agent: agent, sections: pinTable.sections,
                          pinnedBundles: pinnedBundles)
        var updates = agentUpdatesForUnsavedKeys(desired: result.agent, current: agent, saved: storeBefore)
        for (key, value) in savedSlotsToRestore(store: result.store, agent: agent) where storeBefore[key] != nil {
            updates[key] = value
        }
        guard result.store != storeBefore || !updates.isEmpty else { return false }
        let count = agentIconKeysMissingFromStore(agent: agent, store: storeBefore).count
        logMenuBarPositions("positions after new icon placement (store)", positions: result.store)
        defaults.values = result.store
        if !updates.isEmpty {
            do {
                try MenuBarTrailingPositions.writeAgentUpdates(updates, to: plistURL)
            } catch {
                AppLog.publicDiagnostic("MenuBarOrder: MenuBarAgent write failed: \(error.localizedDescription)")
                return false
            }
        }
        suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicDiagnostic("MenuBarOrder: placed \(count) new icon(s) in hidden band beside controls")
        let knownAfter = statusBundles(in: result.store)
        _ = MenuBarAgentOrder.adoptRoster(from: result.agent, onlyBundles: knownAfter)
        return true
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
        // Nothing sits between the control and the section's edge member, so
        // the edge is already where it belongs: moving it would teleport it.
        guard let nearest = towardClock.max() else { return nil }
        return nearest + (rightmost - nearest) / 2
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
            let rawAgent = MenuBarTrailingPositions.loadAgent(from: url)?.values ?? [:]
            let agent = MenuBarPositionSync.sanitizePositionTable(rawAgent)
            let saved = MenuBarPositionSync.sanitizePositionTable(defaults.values)
            defaults.values = saved
            let seeded = saved.isEmpty
            if !seeded {
                Self.keepSavedOrder(saved: saved, agent: agent, defaults: defaults, url: url)
                DispatchQueue.main.async(execute: completion)
                return
            }
            let known = MenuBarPositionSync.statusBundles(in: defaults.values)
            var early = MenuBarPositionSync.Result(store: defaults.values, agent: agent)
            _ = MenuBarPositionSync.applyRehomeBesideHiddenControl(&early)
            let pinTable = UserDefaultsPinnedSections()
            let sections = Self.adoptRoster(from: early.agent, onlyBundles: seeded ? nil : known)
            let pinnedBundles = Set(pinTable.sections.keys)
            var result = MenuBarPositionSync.launchHonoringMenuBarAgent(
                store: early.store, agent: early.agent, sections: sections)
            if !defaults.values.isEmpty {
                result.store = MenuBarPositionSync.pruneStore(result.store, agent: result.agent,
                                                              pinnedBundles: pinnedBundles,
                                                              catalogFirstSeen: MenuBarPositionSync.catalogFirstSeen())
            }
            let beforeLayout = result.agent
            if seeded {
                result = MenuBarPositionSync.launchRegionLayout(result, sections: pinTable.sections)
            } else {
                _ = MenuBarPositionSync.promotePinnedSectionsFromAgent(agent: agent, store: result.store)
                let pinsAfter = UserDefaultsPinnedSections().sections
                result = MenuBarPositionSync.restorePinnedAlwaysHiddenFromRawAgent(
                    result, rawAgent: agent, sections: pinsAfter)
                result.store = MenuBarPositionSync.storePinnedSlotsFromAgent(
                    result.store, agent: early.agent, sections: pinsAfter)
            }
            if MenuBarPositionSync.applyRehomeBesideHiddenControl(&result) {
                MenuBarPositionSync.logMenuBarPositions("positions after rehome beside hidden control",
                                                        positions: result.agent)
            }
            if seeded, result.agent != beforeLayout {
                MenuBarPositionSync.logMenuBarPositions("positions after launch region layout",
                                                        positions: result.agent)
                MenuBarPositionSync.suppressSteadyPullUntil =
                    Date().timeIntervalSinceReferenceDate + 45
            } else if !seeded {
                MenuBarPositionSync.suppressSteadyPullUntil =
                    Date().timeIntervalSinceReferenceDate + 45
            }
            defaults.values = result.store
            // Do not reload MenuBarAgent. Unloading it drops every other app's
            // status item, and most of them do not come back until that app
            // is opened again.
            let updates = MenuBarPositionSync.agentUpdates(desired: result.agent, current: agent)
            if !updates.isEmpty {
                if seeded { backup(url) }
                try? MenuBarTrailingPositions.writeAgentUpdates(updates, to: url)
            }
            if !seeded {
                let knownAfter = MenuBarPositionSync.statusBundles(in: result.store)
                _ = Self.adoptRoster(from: result.agent, onlyBundles: knownAfter)
                _ = MenuBarPositionSync.promotePinnedSectionsFromAgent(agent: result.agent, store: result.store)
            }
            if seeded {
                if result.agent != beforeLayout {
                    AppLog.publicLine("MenuBarOrder: launch region layout wrote to MenuBarAgent")
                } else {
                    AppLog.publicLine("MenuBarOrder: seeded positions from MenuBarAgent")
                }
            } else {
                AppLog.publicLine("MenuBarOrder: launch mirrored MenuBarAgent into prefs (no renumber)")
            }
            DispatchQueue.main.async(execute: completion)
        }
    }

    /// Prefs already name the bar. Keep those slots. A brand-new icon still
    /// gets the hidden band, and only that key is written back to MenuBarAgent.
    private static func keepSavedOrder(saved: [String: Double], agent: [String: Double],
                                       defaults: UserDefaultsMenuBarPositions, url: URL) {
        let pins = UserDefaultsPinnedSections().sections
        var result = MenuBarPositionSync.launchKeepingSavedOrder(
            store: saved, agent: agent, sections: pins)
        // A shared slot is a collapsed stack. Spreading it here invents an order
        // the user never chose, and moving icons back into their pin band on
        // launch packs them against the arrow. Keep the saved numbers.
        let pinnedBundles = Set(pins.keys)
        result.store = MenuBarPositionSync.pruneStore(result.store, agent: result.agent,
                                                      pinnedBundles: pinnedBundles,
                                                      catalogFirstSeen: MenuBarPositionSync.catalogFirstSeen())
        defaults.values = result.store
        let updates = MenuBarPositionSync.agentUpdatesForUnsavedKeys(
            desired: result.agent, current: agent, saved: saved)
        if !updates.isEmpty {
            try? MenuBarTrailingPositions.writeAgentUpdates(updates, to: url)
        }
        MenuBarPositionSync.suppressSteadyPullUntil = Date().timeIntervalSinceReferenceDate + 45
        AppLog.publicLine("MenuBarOrder: launch kept the saved order")
        restoreSavedSlotsAfterLaunch(url: url)
    }

    /// MenuBarAgent can move the arrow and its neighbors while the status items
    /// come back. Put the saved slots back, without computing new ones.
    private static func restoreSavedSlotsAfterLaunch(url: URL) {
        for delay in [1.0, 2.5, 5.0, 9.0, 16.0, 24.0, 32.0] {
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                if MenuBarPositionSync.isMenuBarDragInProgress() { return }
                if MenuBarPositionSync.stillAcceptingDrag(until: MenuBarPositionSync.acceptDragUntil) { return }
                let store = MenuBarPositionSync.sanitizePositionTable(UserDefaultsMenuBarPositions().values)
                guard !store.isEmpty,
                      let agent = MenuBarTrailingPositions.loadAgent(from: url)?.values else { return }
                let updates = MenuBarPositionSync.savedSlotsToRestore(
                    store: store, agent: MenuBarPositionSync.sanitizePositionTable(agent))
                guard !updates.isEmpty else { return }
                try? MenuBarTrailingPositions.writeAgentUpdates(updates, to: url)
                AppLog.publicLine("MenuBarOrder: launch restored saved slots")
            }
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
    private var wasDeferringMenuBarDrag = false
    private var dragEndedObserver: NSObjectProtocol?
    private var newIconObserver: NSObjectProtocol?

    init(url: URL = MenuBarTrailingPositions.storeURL, onPlaced: @escaping () -> Void = {}) {
        self.url = url
        self.onPlaced = onPlaced
        dragEndedObserver = NotificationCenter.default.addObserver(
            forName: .menuBarDragEnded, object: nil, queue: nil
        ) { [weak self] _ in
            self?.schedulePull(after: 0)
        }
        newIconObserver = NotificationCenter.default.addObserver(
            forName: .menuBarNewStatusIconExpected, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            for delay in [0.12, 0.35, 0.75, 1.5] {
                self.schedulePull(after: delay)
            }
        }
        queue.sync { self.arm() }
    }

    deinit {
        scheduledPull?.cancel()
        source?.cancel()
        if let dragEndedObserver { NotificationCenter.default.removeObserver(dragEndedObserver) }
        if let newIconObserver { NotificationCenter.default.removeObserver(newIconObserver) }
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

    private func schedulePull(after delay: TimeInterval? = nil) {
        scheduledPull?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scheduledPull = nil
            self.pull()
        }
        scheduledPull = work
        let wait = delay ?? pullDebounce
        queue.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func pull() {
        if MenuBarAgentWriteGuard.ignoresFileEvent() { return }
        if MenuBarPositionSync.isPrimaryMouseButtonDown() {
            if MenuBarPositionSync.controlClickInProgress {
                schedulePull(after: 0.05)
                return
            }
            let draggingInBar = MenuBarPositionSync.dragSessionAgentSnapshot != nil
                || MenuBarPositionSync.pointerIsOverMenuBar()
            if draggingInBar {
                MenuBarPositionSync.userIsDragging = true
                if MenuBarPositionSync.dragSessionAgentSnapshot == nil {
                    MenuBarPositionSync.beginDragSession()
                }
                MenuBarPositionSync.noteMenuBarPointerSample()
                MenuBarPositionSync.dragTouchedFile = true
                wasDeferringMenuBarDrag = true
                schedulePull(after: 0.05)
                return
            }
        }
        if wasDeferringMenuBarDrag {
            if MenuBarPositionSync.isMenuBarDragInProgress() {
                schedulePull(after: 0.05)
                return
            }
            wasDeferringMenuBarDrag = false
            // Mouse-up on the monitor records whether this press moved.
            // Settle after that, so a drag is not restored as a click.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                MenuBarPositionSync.noteDragEnded()
            }
        }
        if MenuBarPositionSync.isMenuBarDragInProgress() {
            MenuBarPositionSync.dragTouchedFile = true
            return
        }
        if MenuBarPositionSync.stillAcceptingDrag(until: MenuBarPositionSync.acceptDragUntil) {
            guard !MenuBarPositionSync.isMenuBarDragInProgress() else { return }
            if MenuBarPositionSync.keepDraggedPositions().changed
                || MenuBarPositionSync.attemptDragRenumberFromMenuBar() {
                // Leave the accept window open so the drop is not followed by
                // an idle restore while MenuBarAgent is still applying it.
            }
            return
        }
        MenuBarPositionSync.acceptDragUntil = 0
        if MenuBarPositionSync.dragSessionAgentSnapshot != nil {
            MenuBarPositionSync.endDragSession()
        }
        if MenuBarPositionSync.suppressSteadyPullUntil
            > Date().timeIntervalSinceReferenceDate {
            guard !MenuBarPositionSync.isMenuBarDragInProgress() else { return }
            let store = UserDefaultsMenuBarPositions().values
            if let agent = MenuBarPositionSync.agentForDragSync(store: store, plistURL: url) {
                if MenuBarPositionSync.tryApplyNewIconsFromAgent(agent, plistURL: url) {
                    let notify = onPlaced
                    DispatchQueue.main.async(execute: notify)
                    return
                }
                let storeNow = UserDefaultsMenuBarPositions().values
                if MenuBarPositionSync.needsPull(store: storeNow, agent: agent),
                   MenuBarPositionSync.attemptDragRenumberFromMenuBar() {
                    let notify = onPlaced
                    DispatchQueue.main.async(execute: notify)
                    return
                }
                _ = MenuBarPositionSync.restoreSavedSlotsIfIdle(plistURL: url)
            }
            return
        }
        let defaults = UserDefaultsMenuBarPositions()
        let store = defaults.values
        guard let agent = MenuBarPositionSync.agentForDragSync(store: store, plistURL: url) else { return }
        let fingerprint = MenuBarPositionSync.agentFingerprint(agent)
        if fingerprint == lastSkippedAgentFingerprint { return }
        if !store.isEmpty, !MenuBarPositionSync.needsPull(store: store, agent: agent) {
            lastSkippedAgentFingerprint = fingerprint
            return
        }
        lastSkippedAgentFingerprint = fingerprint
        guard !store.isEmpty else {
            _ = MenuBarAgentOrder.adoptRoster(from: agent)
            return
        }
        guard MenuBarPositionSync.needsPull(store: store, agent: agent) else { return }
        if !MenuBarPositionSync.agentIconKeysMissingFromStore(agent: agent, store: store).isEmpty,
           MenuBarPositionSync.tryApplyNewIconsFromAgent(agent, plistURL: url) {
            let notify = onPlaced
            DispatchQueue.main.async(execute: notify)
            return
        }
        if MenuBarPositionSync.attemptDragRenumberFromMenuBar() {
            let notify = onPlaced
            DispatchQueue.main.async(execute: notify)
            return
        }
        if MenuBarPositionSync.tryApplyNewIconsFromAgent(agent, plistURL: url) {
            let notify = onPlaced
            DispatchQueue.main.async(execute: notify)
            return
        }
        if MenuBarPositionSync.restoreSavedSlotsIfIdle(plistURL: url) {
            return
        }
        schedulePull(after: 0.25)
    }
}
