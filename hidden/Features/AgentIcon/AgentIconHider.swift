//
//  AgentIconHider.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

#if HIDDENBAR_NATIVE_VISIBILITY

// macOS 27.3+ leaves a permanent menu bar icon for any app granted System &
// App Protection Override, owned by AXVisualSupportAgent, and System Settings
// has no switch for it. Control Center's menu bar list is the one place that
// does: `trackedApplications` holds key/value pairs, one per app, each carrying
// `isAllowed`. Turning that off for the agent removes the icon.
//
// The decisions are plain values so a test reads them without a menu bar, an
// agent process, or a real preference domain.

/// The agent whose icon this hides, and the two places its state lives.
enum AgentIconTarget {
    static let bundleIdentifier = "com.apple.accessibility.AXVisualSupportAgent"

    /// Control Center's own group container. Its `trackedApplications` is a
    /// binary plist of alternating key and value entries, so a write that
    /// returns a flat array must be decoded before it is read back.
    static let controlCenterDomain = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter").path

    /// The agent's own domain, where macOS keeps the icon's visibility.
    static let agentDomain = bundleIdentifier
    static let statusItemKey = "NSStatusItem VisibleCC Item-0"
    static let trackedKey = "trackedApplications"
}

/// Reads and writes Control Center's menu bar list. `entries` is injected so a
/// test drives the pair layout without the real domain.
enum AgentIconTracker {
    /// One `trackedApplications` entry: the key half and the value half.
    struct Entry {
        /// The key as Control Center stores it. A newer macOS may add fields
        /// this app does not know, so a pair is copied and only `isAllowed` is
        /// replaced rather than rebuilt.
        static func key(_ bundleIdentifier: String) -> [String: Any] { ["bundle": ["_0": bundleIdentifier]] }

        static func bundleIdentifier(of key: Any) -> String? {
            guard let dict = key as? [String: Any], let bundle = dict["bundle"] as? [String: Any] else { return nil }
            return bundle["_0"] as? String
        }

        /// The value for an entry this app adds; an existing pair keeps its own.
        static func value(_ bundleIdentifier: String, allowed: Bool) -> [String: Any] {
            let key = key(bundleIdentifier)
            return ["isAllowed": allowed, "location": key, "menuItemLocations": [key]]
        }
    }

    /// The plan for one apply, free of AppKit and storage.
    struct Plan {
        /// The entries to write back, already paired.
        var entries: [Any]
        /// True when the agent had no entry, so one is added.
        var addsEntry: Bool
        /// False when the domain could not be read at all. An unreadable domain
        /// is never treated as an empty allowlist, or the write would erase it.
        var domainReadable: Bool
    }

    /// Decodes the raw preference value. Control Center hands back either a
    /// decoded array or the binary plist's `Data`, depending on its cache.
    static func entries(from raw: Any?) -> [Any]? {
        if let decoded = raw as? [Any] { return decoded }
        if let data = raw as? Data, let decoded = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any] {
            return decoded
        }
        return nil
    }

    /// Turns the agent's entry off. An entry already off needs no flip, so
    /// MenuBarAgent is not woken for a change that changes nothing. An odd entry
    /// count means a format this app does not understand, so the list is left
    /// alone rather than rewritten.
    static func plan(entries: [Any]?, target: String = AgentIconTarget.bundleIdentifier) -> Plan {
        guard let entries else { return Plan(entries: [], addsEntry: false, domainReadable: false) }
        guard entries.count.isMultiple(of: 2) else { return Plan(entries: entries, addsEntry: false, domainReadable: true) }
        for index in stride(from: 0, to: entries.count, by: 2) where Entry.bundleIdentifier(of: entries[index]) == target {
            guard var value = entries[index + 1] as? [String: Any] else { continue }
            guard value["isAllowed"] as? Bool != false else {
                return Plan(entries: entries, addsEntry: false, domainReadable: true)
            }
            value["isAllowed"] = false
            var updated = entries
            updated[index + 1] = value
            return Plan(entries: updated, addsEntry: false, domainReadable: true)
        }
        var updated = entries
        updated.insert(contentsOf: [Entry.key(target), Entry.value(target, allowed: false)], at: 0)
        return Plan(entries: updated, addsEntry: true, domainReadable: true)
    }

    /// The reverse of `plan`: turns the agent's entry back on, so macOS's own
    /// setting decides once more.
    static func planShown(entries: [Any], target: String = AgentIconTarget.bundleIdentifier) -> [Any] {
        var updated = entries
        for index in stride(from: 0, to: entries.count, by: 2) where Entry.bundleIdentifier(of: entries[index]) == target {
            guard var value = entries[index + 1] as? [String: Any] else { continue }
            value["isAllowed"] = true
            updated[index + 1] = value
        }
        return updated
    }
}

/// Applies the plan and puts the icon back when the preference goes off. The
/// writes go through `CFPreferences` with the group container's path as the
/// domain, the same route MenuBarAgent's own settings take.
final class AgentIconHider {
    static let shared = AgentIconHider()

    private let domain: String

    init(domain: String = AgentIconTarget.controlCenterDomain) {
        self.domain = domain
    }

    /// The one route both the Settings switch and launch take: off restores,
    /// on writes. Returns false when nothing could be written.
    @discardableResult
    func apply() -> Bool {
        (AppDefaults.store.object(forKey: UserDefaults.Key.agentFallbackIconHidden) as? Bool ?? false)
            ? hide() : show()
    }

    private func hide() -> Bool {
        let plan = AgentIconTracker.plan(entries: AgentIconTracker.entries(from: readTracked()))
        guard plan.domainReadable else {
            NSLog("AgentIcon: the Control Center menu bar list could not be read; left alone")
            return false
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plan.entries, format: .binary, options: 0) else {
            return false
        }
        write(data, key: AgentIconTarget.trackedKey, domain: domain)
        writeStatusItem(false)
        NSLog("AgentIcon: hid the fallback icon, added a new entry: \(plan.addsEntry)")
        return true
    }

    /// Shows the icon again: the entry goes back to allowed and the visibility
    /// key is lifted, so macOS decides.
    private func show() -> Bool {
        guard let entries = AgentIconTracker.entries(from: readTracked()) else { return false }
        if let data = try? PropertyListSerialization.data(fromPropertyList: AgentIconTracker.planShown(entries: entries),
                                                          format: .binary, options: 0) {
            write(data, key: AgentIconTarget.trackedKey, domain: domain)
        }
        writeStatusItem(nil)
        NSLog("AgentIcon: showed the fallback icon again")
        return true
    }

    /// Reads and synchronizes Control Center's domain, so a write that follows
    /// one of MenuBarAgent's cannot be lost. A missing key over a populated
    /// domain is an empty list; an unreadable domain is `nil`.
    private func readTracked() -> Any? {
        let domainCF = domain as CFString
        guard CFPreferencesSynchronize(domainCF, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { return nil }
        if let raw = CFPreferencesCopyValue(AgentIconTarget.trackedKey as CFString, domainCF,
                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) {
            return raw
        }
        guard let keys = CFPreferencesCopyKeyList(domainCF, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              CFArrayGetCount(keys) > 0 else { return nil }
        return []
    }

    private func write(_ value: Any?, key: String, domain: String) {
        CFPreferencesSetValue(key as CFString, value as CFPropertyList?, domain as CFString,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    private func writeStatusItem(_ value: Bool?) {
        let domainCF = AgentIconTarget.agentDomain as CFString
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            CFPreferencesSetValue(AgentIconTarget.statusItemKey as CFString, value as CFPropertyList?,
                                  domainCF, kCFPreferencesCurrentUser, host)
        }
        CFPreferencesSynchronize(domainCF, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}

#endif