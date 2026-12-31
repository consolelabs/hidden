//
//  SettingsModel.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import Foundation

// The decisions behind the Settings window, kept free of AppKit so both test
// bundles can check them: which build this is, which panes it shows, what the
// status card says, and how the auto-hide popup maps onto the stored prefs.

enum SettingsBuild: Equatable {
    /// GitHub / Homebrew build: Sparkle updates, native hiding on macOS 27.
    case direct
    /// Mac App Store build: sandboxed, separator engine only.
    case appStore

    static var current: SettingsBuild {
        #if HIDDENBAR_NATIVE_VISIBILITY
        return .direct
        #else
        return .appStore
        #endif
    }

    /// The native engine runs only in the direct build on macOS 27 and later.
    func usesNativeEngine(osMajorVersion: Int) -> Bool {
        self == .direct && osMajorVersion >= 27
    }
}

enum SettingsTab: String, CaseIterable {
    case general
    case menuBarApps
    case appearance
    case advanced
    case about

    /// English text, which is also the Localizable.strings key.
    var titleKey: String {
        switch self {
        case .general: return "General"
        case .menuBarApps: return "Icons"
        case .appearance: return "Appearance"
        case .advanced: return "Advanced"
        case .about: return "About"
        }
    }

    /// Icons lists the pinned sections, which only the native engine
    /// has; the pane appears once that feature registers its content.
    static func visibleTabs(build: SettingsBuild, osMajorVersion: Int, menuBarAppsAvailable: Bool) -> [SettingsTab] {
        let showsApps = menuBarAppsAvailable && build.usesNativeEngine(osMajorVersion: osMajorVersion)
        return allCases.filter { $0 != .menuBarApps || showsApps }
    }
}

/// Why macOS 27 hides what a row stands for, whatever its section says.
enum HiddenByMacOS: Equatable {
    /// An app the user can move to /Applications.
    case movable(URL)
    /// A helper another app installed in a Library folder, or a bare executable. It stays where it is.
    case helper(URL)
    /// Focus, Now Playing and the like. Not locked: with the pause switch on, Visible works.
    case systemExtras

    init(bundleURL: URL) {
        let parts = bundleURL.standardizedFileURL.pathComponents
        guard let app = parts.firstIndex(where: { $0.hasSuffix(".app") }), !parts[..<app].contains("Library") else {
            self = .helper(bundleURL)
            return
        }
        // An app inside another moves with it.
        self = .movable(URL(fileURLWithPath: NSString.path(withComponents: Array(parts[...app])), isDirectory: true))
    }

    /// What Finder shows.
    var url: URL? {
        switch self {
        case .movable(let url), .helper(let url): return url
        case .systemExtras: return nil
        }
    }

    /// Not for an app opened from its download: Gatekeeper runs it from a hidden folder with a random name.
    var canShowInFinder: Bool { url.map { !RunningFolder.isTemporary($0) } ?? false }

    /// The button of the note, nil for none.
    var buttonTitle: String? {
        if self == .systemExtras { return "Open Advanced".localized }
        return canShowInFinder ? "Show in Finder".localized : nil
    }

    /// The mark, for VoiceOver and as a tooltip.
    var label: String {
        (self == .systemExtras ? "macOS hides these items" : "macOS hides this app").localized
    }

    var note: String {
        switch self {
        case .movable:
            return "macOS hides this app because it is not in the Applications folder (/Applications). Move it there and open it again to choose its section.".localized
        case .helper:
            return "macOS hides this app because it runs from outside /Applications. To keep it visible, turn on “Pause hiding” in Advanced.".localized
        case .systemExtras:
            return "macOS hides Focus, Now Playing, Live Activities and Siri whenever icons are hidden. With this row on Visible, “Pause hiding” in Advanced keeps them, but then nothing hides while one shows.".localized
        }
    }
}

/// How tall the Settings window is, tab bar included.
enum SettingsWindowHeight {
    /// The tallest the window gets by itself, so it fits a laptop screen. The user can drag it taller.
    static let unchosenMax: CGFloat = 720

    /// The window for a pane that needs `needed`, before the user dragged anything. Also the
    /// smallest it can be dragged to: no pane ever shows less than this.
    static func smallest(needed: CGFloat, screen: CGFloat) -> CGFloat {
        min(needed, unchosenMax, screen)
    }

    /// `chosen` is the height the user dragged the window to, 0 for none.
    static func height(needed: CGFloat, chosen: CGFloat, screen: CGFloat) -> CGFloat {
        min(max(smallest(needed: needed, screen: screen), chosen), screen)
    }

    /// `frame` with a new height and the same top edge.
    static func resized(_ frame: CGRect, to height: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
    }

    /// The same, moved into `visible`, the usable part of the screen the window is on. All of it
    /// lands there, so its new height can not put most of the window on another screen.
    static func fitted(_ frame: CGRect, to height: CGFloat, in visible: CGRect) -> CGRect {
        var fitted = resized(frame, to: height)
        fitted.origin.x = max(visible.minX, min(fitted.minX, visible.maxX - fitted.width))
        fitted.origin.y = max(visible.minY, min(fitted.minY, visible.maxY - height))
        return fitted
    }
}

/// The card at the top of General. One state at a time, most blocking first.
enum SettingsStatus: Equatable {
    case working
    /// Hiding works, and no app is hidden yet.
    case nothingHidden
    case needsAccessibility
    case outsideApplications
    case appStoreOnMacOS27
    /// macOS refused the restriction hiding needs; no setting changes that.
    case macOSBlocksHiding
    /// macOS gives the arrow no place in the menu bar.
    case arrowMissing

    static func resolve(build: SettingsBuild, osMajorVersion: Int,
                        runsFromApplicationsFolder: Bool, accessibilityMissing: Bool,
                        hidingBlockedByOS: Bool = false, arrowIsMissing: Bool = false,
                        nothingIsHidden: Bool = false) -> SettingsStatus {
        let working: SettingsStatus = nothingIsHidden ? .nothingHidden : .working
        // Before macOS 26 System Settings has no Menu Bar page to send the user to.
        guard osMajorVersion >= 27 else { return arrowIsMissing && osMajorVersion == 26 ? .arrowMissing : working }
        if build == .appStore { return .appStoreOnMacOS27 }
        // Only a refusal that already happened is known, so it outranks the checks
        // that would have stopped a collapse before macOS was asked.
        if hidingBlockedByOS { return .macOSBlocksHiding }
        if arrowIsMissing { return .arrowMissing }
        // Outside /Applications macOS 27 hides nothing even with the permission,
        // and moving the app can reset the grant, so the move comes first.
        if !runsFromApplicationsFolder { return .outsideApplications }
        if accessibilityMissing { return .needsAccessibility }
        return working
    }

    var isWarning: Bool { self != .working && self != .nothingHidden }
}

/// The folder the status card names when Hidden Bar runs outside /Applications.
enum RunningFolder {
    /// Gatekeeper's translocation and the system temp folders have random
    /// names ("d.", "T"); the card says "a temporary folder" for those.
    static func isTemporary(_ bundleURL: URL) -> Bool {
        let path = bundleURL.standardizedFileURL.path
        return path.contains("/AppTranslocation/")
            || ["/private/var/folders/", "/var/folders/", "/private/tmp/", "/tmp/"].contains { path.hasPrefix($0) }
    }

    static func displayName(of bundleURL: URL,
                            displayName: (String) -> String = { FileManager.default.displayName(atPath: $0) }) -> String {
        isTemporary(bundleURL) ? "a temporary folder".localized : displayName(bundleURL.deletingLastPathComponent().path)
    }
}

/// What marks the edge between hidden and shown icons in the preview strip.
enum PreviewBoundary: Equatable {
    /// macOS 27 direct build: the arrow itself.
    case arrow
    /// Separator engine: the "|" item just left of the arrow.
    case separator

    static func forEngine(native: Bool) -> PreviewBoundary {
        native ? .arrow : .separator
    }

    var dragHint: String {
        switch self {
        case .arrow: return "Hold ⌘ and drag an icon left of the arrow to hide it.".localized
        case .separator: return "Hold ⌘ and drag an icon left of the | separator to hide it.".localized
        }
    }
}

/// One popup for the old "Automatically hide icon after" checkbox and its
/// delay popup. "Never" turns isAutoHide off and keeps the stored delay, so the
/// menu's "Hide Icons Again Automatically" still comes back with the delay the user had.
enum AutoHideChoice: Equatable {
    case never
    case after(seconds: Double)

    static let delays: [Double] = [5, 10, 15, 30, 60]
    static let all: [AutoHideChoice] = [.never] + delays.map { .after(seconds: $0) }

    init(isAutoHide: Bool, seconds: Double) {
        guard isAutoHide else { self = .never; return }
        // Same fallback as the old popup: an unknown delay reads as 5 seconds.
        self = .after(seconds: Self.delays.contains(seconds) ? seconds : Self.delays[0])
    }

    var index: Int { Self.all.firstIndex(of: self) ?? 0 }

    var titleKey: String {
        switch self {
        case .never: return "Never"
        case .after(let seconds) where seconds >= 60: return "After 1 minute"
        case .after: return "After %d seconds"
        }
    }

    /// The prefs to write: isAutoHide, and the delay when one was picked.
    var stored: (isAutoHide: Bool, seconds: Double?) {
        switch self {
        case .never: return (false, nil)
        case .after(let seconds): return (true, seconds)
        }
    }
}

/// The hover-to-expand wait offered in Settings. A value set from the command
/// line that is not in the list selects the nearest one, without rewriting it.
enum HoverDelayChoice {
    /// The wait when nothing is stored; Preferences reads it from here.
    static let defaultDelay: TimeInterval = 0.3
    static let delays: [TimeInterval] = [0, 0.1, 0.2, 0.3, 0.5, 1]

    static func index(for seconds: TimeInterval) -> Int {
        let nearest = delays.enumerated().min { abs($0.element - seconds) < abs($1.element - seconds) }
        return nearest?.offset ?? 0
    }

    /// "Instantly" for 0, else the duration as macOS writes it in this language.
    static func title(for seconds: TimeInterval, locale: Locale = .current) -> String {
        guard seconds > 0 else { return "Instantly".localized }
        let formatter = MeasurementFormatter()
        formatter.locale = locale
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.maximumFractionDigits = 1
        return formatter.string(from: Measurement(value: seconds, unit: UnitDuration.seconds))
    }
}
