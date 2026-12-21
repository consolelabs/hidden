//
//  LiveActivityHider.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

#if HIDDENBAR_NATIVE_VISIBILITY

// macOS shows a Live Activity pill in the menu bar for every app that uses
// Protection Override, and no System Settings switch hides it. Accessibility
// keeps one list of the clients whose pill is hidden,
// `APIUsageLiveActivityHiddenClients` in the `com.apple.universalaccess`
// domain, and two private symbols in /usr/lib/libAccessibility.dylib read and
// write it. Settings > Advanced offers "Hide the Live Activity pill" for every
// client macOS has seen.
//
// The decisions are plain values so a test reads them without a menu bar, a
// pill, or a real preference domain.

/// What Hidden Bar does with the Live Activity pills. One switch, like the
/// agent-icon row beside it: on hides every pill, off shows them again.
enum LiveActivityMode: Int, CaseIterable {
    /// Hidden for every client that uses Protection Override, including new ones.
    case allApps
    /// macOS shows it; Hidden Bar lifts the hides it made itself.
    case shown

    /// True when this mode hides the pill.
    var hides: Bool { self == .allApps }

    /// Hidden by default: the pill is the only thing macOS shows for an app that
    /// uses Protection Override, and it sits left of the arrow where an icon
    /// cannot be dragged out (#610).
    static let `default`: LiveActivityMode = .allApps

    /// Anything unknown or missing reads as the default.
    init(storedValue: Int?) {
        self = storedValue.flatMap(LiveActivityMode.init(rawValue:)) ?? .default
    }
}

/// The clients whose pill this hides, and where their state lives.
enum LiveActivityTarget {
    /// Accessibility's own domain, which holds both the hidden list and the
    /// list of clients macOS has seen.
    static let domain = "com.apple.universalaccess"
    static let hiddenClientsKey = "APIUsageLiveActivityHiddenClients"
    static let clientsKey = "DisplayInUseState"

    /// The two private symbols. The dylib is a stub on disk, so they are
    /// resolved at runtime rather than linked.
    static let library = "/usr/lib/libAccessibility.dylib"
    static let hiddenSetter = "_AXAPIUsageSetLiveActivityHiddenForClient"

    /// The identity key prefix macOS stores; the setter takes the bare id.
    static func normalize(_ identityKey: String) -> String {
        for prefix in ["bundle:", "path:"] where identityKey.hasPrefix(prefix) {
            return String(identityKey.dropFirst(prefix.count))
        }
        return identityKey
    }
}

/// Reads the client list and the saved hidden list, and plans the writes. The
/// values are injected so a test drives them without the real domain.
enum LiveActivityTracker {
    /// The plan for one apply, free of AppKit and storage.
    struct Plan {
        /// The client ids to hide, or to show again when the mode is `.shown`.
        var ids: [String]
        /// False when the domain could not be read at all. An unreadable domain
        /// is never treated as an empty list, or the write would erase it.
        var domainReadable: Bool
        /// True when the ids differ from what is hidden now, so an apply is due.
        var changes: Bool
    }

    /// Decodes the raw preference value: a decoded array of strings, or the
    /// binary plist's `Data`. Anything else reads as unreadable.
    static func clients(from raw: Any?) -> [String]? {
        if let decoded = raw as? [String] { return decoded }
        if let data = raw as? Data,
           let decoded = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String] {
            return decoded
        }
        return nil
    }

    /// The clients macOS has seen, from `DisplayInUseState`'s binary plist: one
    /// id per `client.identityKey`, with the `bundle:` / `path:` prefix stripped.
    /// The order is kept, so a write that follows is stable.
    static func detectedClients(from raw: Any?) -> [String]? {
        guard let data = raw as? Data,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entries = plist["clients"] as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        var ids: [String] = []
        for entry in entries {
            guard let identityKey = (entry["client"] as? [String: Any])?["identityKey"] as? String else { continue }
            let id = LiveActivityTarget.normalize(identityKey)
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            ids.append(id)
        }
        return ids
    }

    /// The ids to write. `.allApps` hides every client macOS has seen, plus any
    /// already hidden: an app may have kept its pill after its last use, and
    /// dropping it would show the pill again. `.shown` lifts only the hides of
    /// clients macOS still lists, so a client hidden before Hidden Bar ever ran
    /// stays hidden.
    static func plan(mode: LiveActivityMode, detected: [String]?, hidden: [String]?) -> Plan {
        guard let detected else { return Plan(ids: [], domainReadable: false, changes: false) }
        let hidden = hidden ?? []
        switch mode {
        case .allApps:
            var seen = Set(detected)
            var ids = detected
            for id in hidden where seen.insert(id).inserted { ids.append(id) }
            return Plan(ids: ids, domainReadable: true, changes: Set(hidden) != Set(ids))
        case .shown:
            let ids = hidden.filter { detected.contains($0) }
            return Plan(ids: ids, domainReadable: true, changes: !ids.isEmpty)
        }
    }
}

/// Applies the plan and puts the pills back when the mode changes. The setter
/// writes straight through to disk, so no `defaults` fallback is needed
/// (measured on macOS 27.3: a `defaults export` right after a `set` shows the
/// appended id, and `set(id, false)` removes it again).
final class LiveActivityHider {
    static let shared = LiveActivityHider()

    private let queue = DispatchQueue(label: "com.dwarvesv.minimalbar.liveActivity", qos: .utility)
    private let lock = NSLock()
    private var queued = false

    /// The one route both the Settings popup and launch take. Calls that arrive
    /// while one is already waiting are folded into it, so a burst of
    /// `.prefsChanged` costs one pass.
    func apply() {
        lock.lock()
        if queued { lock.unlock(); return }
        queued = true
        lock.unlock()
        queue.async { [weak self] in
            self?.lock.lock()
            self?.queued = false
            self?.lock.unlock()
            self?.applyNow()
        }
    }

    private func applyNow() {
        // Read straight from the store, the way AgentIconHider does: this file
        // also compiles into HiddenBarTests, which has no Preferences.
        let mode = (AppDefaults.store.object(forKey: UserDefaults.Key.liveActivityPillHidden) as? Bool ?? true)
            ? LiveActivityMode.allApps : LiveActivityMode.shown
        let domain = LiveActivityTarget.domain as CFString
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let plan = LiveActivityTracker.plan(
            mode: mode,
            detected: LiveActivityTracker.detectedClients(from: read(LiveActivityTarget.clientsKey, domain)),
            hidden: LiveActivityTracker.clients(from: read(LiveActivityTarget.hiddenClientsKey, domain)))
        guard plan.domainReadable else {
            NSLog("LiveActivity: \(LiveActivityTarget.domain) could not be read; left alone")
            return
        }
        guard plan.changes else {
            NSLog("LiveActivity: the pill is already \(mode.hides ? "hidden" : "shown"); nothing to write")
            return
        }
        guard let setter = symbol(LiveActivityTarget.hiddenSetter) else {
            NSLog("LiveActivity: \(LiveActivityTarget.library) has no \(LiveActivityTarget.hiddenSetter); left alone")
            return
        }
        for id in plan.ids { setter(id as CFString, mode.hides) }
        NSLog("LiveActivity: \(mode.hides ? "hid" : "showed") the pill for \(plan.ids.count) app(s)")
    }

    private func read(_ key: String, _ domain: CFString) -> Any? {
        CFPreferencesCopyValue(key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    /// Resolves the private setter. The dylib is a stub on disk, so it is opened
    /// at runtime; a missing symbol reads as nil rather than a crash.
    private func symbol(_ name: String) -> (@convention(c) (CFString, Bool) -> Bool)? {
        guard let handle = dlopen(LiveActivityTarget.library, RTLD_LAZY),
              let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: (@convention(c) (CFString, Bool) -> Bool).self)
    }
}

#endif