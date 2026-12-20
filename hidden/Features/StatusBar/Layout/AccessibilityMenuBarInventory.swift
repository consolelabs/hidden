//
//  AccessibilityMenuBarInventory.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices
import os

// Lists other apps' status items through public Accessibility API: every running
// app's AXExtrasMenuBar children, with the owning bundle from the process.
// Needs the Accessibility permission, and does not work inside the App Sandbox
// (the sandbox denies the mach-lookup to com.apple.axserver even when the
// permission is granted), so only the non-sandboxed direct build uses it.
final class AccessibilityMenuBarInventory: MenuBarInventoryProviding {
    private static let messagingTimeout: Float = 0.1
    // Apps that time out in the concurrent pass get one more read, alone and with
    // more time, so a busy app is not dropped from the allow list and hidden.
    private static let retryTimeout: Float = 0.5

    private typealias App = (pid: pid_t, bundleIdentifier: String?, name: String?, runsOutsideApplicationsFolder: Bool)

    private var hasRequestedAuthorization = false
    private let coalesceLock = NSLock()
    /// One walk at a time. A full walk satisfies every waiter; partial waiters get a filter.
    private var coalesceInFlight = false
    private var activeWalkIsFull = false
    private var coalesceScope: Set<String> = []
    private var coalesceFullCompletions: [([MenuBarInventoryItem]) -> Void] = []
    private var coalescePartialWaiters: [(scope: Set<String>, completion: ([MenuBarInventoryItem]) -> Void)] = []
    /// Batches snapshot requests that arrive in the same main-queue turn into one walk.
    private var walkStartScheduled = false
    private static let appsCacheLock = NSLock()
    private static var cachedStatusCandidates: (uptime: TimeInterval, apps: [App])?
    private static let appsCacheTTL: TimeInterval = 0.5
    /// Apps that expose no Accessibility tree stay that way for this process.
    /// The next walk keeps them visible without another round trip.
    private static var refusedByPID: [pid_t: String] = [:]

    var isAuthorized: Bool {
        return AXIsProcessTrusted()
    }

    // Shows the system prompt once per launch; asking on every collapse would
    // nag while the user is still in System Settings.
    func requestAuthorization() {
        guard !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    // Accessibility round-trips to every app take about a second in total, so the
    // walk runs off the main thread.
    func snapshot(completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        enqueueFull(completion)
    }

    func snapshot(onlyBundles bundles: Set<String>, completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        let scope = bundles.union(MenuBarLayoutResolver.systemItemOwners)
        enqueuePartial(scope: scope, completion: completion)
    }

    private func enqueueFull(_ completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        coalesceLock.lock()
        coalesceFullCompletions.append(completion)
        let inFlight = coalesceInFlight
        coalesceLock.unlock()
        guard !inFlight else { return }
        scheduleWalkStart()
    }

    private func enqueuePartial(scope: Set<String>,
                                completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        coalesceLock.lock()
        coalescePartialWaiters.append((scope, completion))
        let inFlight = coalesceInFlight
        coalesceLock.unlock()
        guard !inFlight else { return }
        scheduleWalkStart()
    }

    private func scheduleWalkStart() {
        coalesceLock.lock()
        guard !walkStartScheduled, !coalesceInFlight else {
            coalesceLock.unlock()
            return
        }
        walkStartScheduled = true
        coalesceLock.unlock()
        DispatchQueue.main.async { [weak self] in
            self?.startBatchedWalk()
        }
    }

    private func startBatchedWalk() {
        coalesceLock.lock()
        walkStartScheduled = false
        guard !coalesceInFlight else {
            coalesceLock.unlock()
            return
        }
        guard !coalesceFullCompletions.isEmpty || !coalescePartialWaiters.isEmpty else {
            coalesceLock.unlock()
            return
        }
        coalesceInFlight = true
        if !coalesceFullCompletions.isEmpty {
            activeWalkIsFull = true
            coalesceScope = []
        } else {
            activeWalkIsFull = false
            coalesceScope = coalescePartialWaiters.reduce(into: Set<String>()) { partial, waiter in
                partial.formUnion(waiter.scope)
            }
        }
        coalesceLock.unlock()
        let onlyBundles = activeWalkIsFull ? nil : coalesceScope
        runWalk(onlyBundles: onlyBundles) { [weak self] items in
            self?.finishWalk(items: items)
        }
    }

    private func finishWalk(items: [MenuBarInventoryItem]) {
        coalesceLock.lock()
        let walkWasFull = activeWalkIsFull
        let walkedScope = coalesceScope
        let fullWaiters = coalesceFullCompletions
        let partialWaiters = coalescePartialWaiters
        coalesceInFlight = false
        activeWalkIsFull = false
        coalesceScope = []
        coalesceFullCompletions = []
        coalescePartialWaiters = []
        coalesceLock.unlock()

        if walkWasFull {
            DispatchQueue.main.async {
                fullWaiters.forEach { $0(items) }
                partialWaiters.forEach { scope, completion in
                    completion(Self.filter(items, toScope: scope))
                }
            }
            scheduleWalkStart()
            return
        }

        var satisfied: [(Set<String>, ([MenuBarInventoryItem]) -> Void)] = []
        var pending: [(Set<String>, ([MenuBarInventoryItem]) -> Void)] = []
        for waiter in partialWaiters {
            if waiter.scope.isSubset(of: walkedScope) {
                satisfied.append(waiter)
            } else {
                pending.append(waiter)
            }
        }
        DispatchQueue.main.async {
            satisfied.forEach { scope, completion in
                completion(Self.filter(items, toScope: scope))
            }
        }

        if !pending.isEmpty {
            let neededScope = pending.reduce(into: walkedScope) { $0.formUnion($1.0) }
            let extraBundles = neededScope.subtracting(walkedScope)
            if extraBundles.isEmpty {
                DispatchQueue.main.async {
                    pending.forEach { scope, completion in
                        completion(Self.filter(items, toScope: scope))
                    }
                }
            } else {
                coalesceLock.lock()
                coalesceInFlight = true
                activeWalkIsFull = false
                coalesceScope = neededScope
                coalescePartialWaiters = pending
                coalesceFullCompletions = fullWaiters
                coalesceLock.unlock()
                runWalk(onlyBundles: extraBundles.union(MenuBarLayoutResolver.systemItemOwners)) { [weak self] extra in
                    guard let self else { return }
                    var merged = items
                    let touched = Set(extra.compactMap(\.bundleIdentifier))
                    merged.removeAll { item in
                        guard let bundle = item.bundleIdentifier else { return false }
                        return touched.contains(bundle)
                    }
                    merged.append(contentsOf: extra)
                    self.finishWalk(items: merged)
                }
                return
            }
        }

        if !fullWaiters.isEmpty {
            coalesceLock.lock()
            coalesceFullCompletions.append(contentsOf: fullWaiters)
            coalesceLock.unlock()
        }
        scheduleWalkStart()
    }

    private static func filter(_ items: [MenuBarInventoryItem], toScope scope: Set<String>) -> [MenuBarInventoryItem] {
        items.filter { item in
            guard let bundle = item.bundleIdentifier else { return true }
            return scope.contains(bundle)
        }
    }

    private func runWalk(onlyBundles: Set<String>?,
                         done: @escaping ([MenuBarInventoryItem]) -> Void) {
        let apps = Self.statusItemCandidates(onlyBundles: onlyBundles)
        let scopeLabel = onlyBundles == nil ? "full" : "partial"
        DispatchQueue.global(qos: .userInitiated).async {
            let interval = MenuBarPerformanceSignpost.beginInventory(scopeLabel, appCount: apps.count)
            let start = Date()
            let items = Self.statusItems(of: apps)
            MenuBarPerformanceSignpost.endInventory(interval)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ownItemsListed = Self.listsStatusItems(pid: ownPID)
            let menuBarHidden = MenuBarHiddenRead.isHidden(items: items, ownItemsListed: ownItemsListed)
            #if DEBUG
            let scope = onlyBundles == nil ? "full" : "partial(\(apps.count))"
            NSLog("NativeVisibility: inventory \(scope) took \(Int(Date().timeIntervalSince(start) * 1000)) ms; own items listed \(ownItemsListed.map(String.init) ?? "unknown"), menu bar hidden \(menuBarHidden)")
            #endif
            DispatchQueue.main.async { [weak self] in
                self?.menuBarWasHiddenAtLastSnapshot = menuBarHidden
                done(items)
            }
        }
    }

    private(set) var menuBarWasHiddenAtLastSnapshot = false

    func snapshot(pid: pid_t, completion: @escaping ([MenuBarInventoryItem]) -> Void) {
        guard let running = NSRunningApplication(processIdentifier: pid), !running.isTerminated,
              Self.mayOwnStatusItems(bundleURL: running.bundleURL, bundleIdentifier: running.bundleIdentifier) else {
            return completion([])
        }
        let app: App = (pid: pid, bundleIdentifier: running.bundleIdentifier, name: running.localizedName,
                        runsOutsideApplicationsFolder: Self.runsOutsideApplicationsFolder(running.bundleURL))
        DispatchQueue.global(qos: .userInitiated).async {
            let items: [MenuBarInventoryItem]
            switch Self.read(app, timeout: Self.retryTimeout) {
            case .items(let read):
                items = read
            case .timedOut:
                items = []
            case .refused:
                items = app.bundleIdentifier.map {
                    [MenuBarInventoryItem(bundleIdentifier: $0, frame: .zero, isUnreadable: true, ownerName: app.name,
                                          runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)]
                } ?? []
            }
            DispatchQueue.main.async { completion(items) }
        }
    }

    private static func listsStatusItems(pid: pid_t) -> Bool? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, retryTimeout)
        var barValue: CFTypeRef?
        let barError = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &barValue)
        if barError == .cannotComplete || barError == .apiDisabled { return nil }
        guard barError == .success, let bar = barValue else { return false }
        var childrenValue: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenValue)
        if childrenError == .cannotComplete { return nil }
        return !((childrenValue as? [AXUIElement])?.isEmpty ?? true)
    }

    private static func statusItemCandidates(onlyBundles: Set<String>?) -> [App] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let now = ProcessInfo.processInfo.systemUptime
        appsCacheLock.lock()
        let cached = cachedStatusCandidates
        appsCacheLock.unlock()
        func buildAll() -> [App] {
            NSWorkspace.shared.runningApplications
                .filter { app in
                    app.processIdentifier != ownPID
                        && mayOwnStatusItems(bundleURL: app.bundleURL, bundleIdentifier: app.bundleIdentifier)
                }
                .map { (pid: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier, name: $0.localizedName,
                        runsOutsideApplicationsFolder: runsOutsideApplicationsFolder($0.bundleURL)) }
        }

        var all: [App]
        if let cached, now - cached.uptime < appsCacheTTL {
            all = cached.apps
        } else {
            all = buildAll()
            appsCacheLock.lock()
            cachedStatusCandidates = (uptime: now, apps: all)
            appsCacheLock.unlock()
        }
        if let onlyBundles {
            let known = Set(all.compactMap(\.bundleIdentifier))
            if !onlyBundles.isSubset(of: known) {
                all = buildAll()
                appsCacheLock.lock()
                cachedStatusCandidates = (uptime: now, apps: all)
                appsCacheLock.unlock()
            }
            return all.filter { app in
                guard let bundle = app.bundleIdentifier else { return false }
                return onlyBundles.contains(bundle)
            }
        }
        return all
    }

    // macOS 27 hides an app run from outside an Applications folder although its
    // bundle id is allowed (#521), as it does Hidden Bar's own arrow. Measured
    // with iStat Menus 7, whose LaunchAgent runs it from ~/Library/Application
    // Support: hidden on 27.0.1 and 27.2.1, kept when run from /Applications.
    // macOS's own processes are left out: SystemUIServer's extras are kept by
    // bundle, and sharingd (/usr/libexec) lists an item no one sees.
    static func runsOutsideApplicationsFolder(_ bundleURL: URL?,
                                              applicationFolders: [URL] = FileManager.default.urls(for: .applicationDirectory,
                                                                                                   in: .localDomainMask)) -> Bool {
        guard let url = bundleURL else { return false }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        if ["/System/", "/usr/", "/Library/Apple/"].contains(where: path.hasPrefix) { return false }
        return !NativeVisibilityEngine.isInApplicationsFolder(url, applicationFolders: applicationFolders)
    }

    // Apps and bare executables (scripts, helpers without an Info.plist) can own
    // status items. Skipping XPC services and extensions (dozens of WebKit
    // helpers, each of which would sit out the timeout) cuts the walk from ~2.8s
    // to ~1s.
    static func mayOwnStatusItems(bundleURL: URL?, bundleIdentifier: String?) -> Bool {
        guard let url = bundleURL else { return bundleIdentifier == nil }
        return !["xpc", "appex"].contains(url.pathExtension)
    }

    // What one app's Accessibility read returned.
    enum AppRead: Equatable {
        case items([MenuBarInventoryItem])
        // The app did not answer within the messaging timeout.
        case timedOut
        // The app answers but exposes no Accessibility tree, so its items and
        // their positions cannot be read. Not read again.
        case refused
    }

    // An app element that lists attributes but not even a role has turned its
    // Accessibility off (Little Snitch on 27.2 lists only a frame); any AppKit or
    // SwiftUI app lists its role, whether or not it has menu-bar items.
    static func refusesAccessibility(attributeNames: [String]?) -> Bool {
        guard let names = attributeNames else { return false }
        return !names.contains(kAXRoleAttribute as String)
    }

    // Each app is an independent IPC round-trip, so they run concurrently; serial
    // walking made collapse lag by the sum of every app's latency. Results keep
    // the running-app order.
    private static func statusItems(of apps: [App]) -> [MenuBarInventoryItem] {
        return collect(count: apps.count,
                       read: { index, timeout in read(apps[index], timeout: timeout) },
                       unanswered: { index in
                           // Unknown items stay visible, wherever they sit: an app that
                           // never answered, or one that answers but shows Accessibility
                           // nothing (Little Snitch, #502), which otherwise is left out of
                           // the allow list and hidden on every collapse. Without a bundle
                           // id nothing could be allowed anyway, and such processes are
                           // mostly daemons.
                           let app = apps[index]
                           guard app.bundleIdentifier != nil else { return [] }
                           return [MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: .zero,
                                                        isUnreadable: true, ownerName: app.name,
                                                        runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)]
                       })
    }

    // Reads every app concurrently with the short timeout, then reads the apps
    // that timed out once more with the longer one. Under concurrent load a slow
    // app can miss the short timeout; dropping it would hide it on collapse even
    // when it sits in the visible section. An app that times out twice, or that
    // refuses Accessibility, gets the items `unanswered` returns for it.
    static func collect(count: Int, read: (Int, Float) -> AppRead,
                        unanswered: (Int) -> [MenuBarInventoryItem]) -> [MenuBarInventoryItem] {
        var results = [AppRead](repeating: .items([]), count: count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let result = read(index, messagingTimeout)
            lock.lock()
            results[index] = result
            lock.unlock()
        }
        let retry = results.indices.filter { results[$0] == .timedOut }
        if !retry.isEmpty {
            DispatchQueue.concurrentPerform(iterations: retry.count) { position in
                let index = retry[position]
                let result = read(index, retryTimeout)
                lock.lock()
                results[index] = result
                lock.unlock()
            }
            let stillMissing = retry.filter { results[$0] == .timedOut }.count
            NSLog("NativeVisibility: re-read \(retry.count) apps that timed out, \(stillMissing) still missing")
        }
        return results.indices.flatMap { index -> [MenuBarInventoryItem] in
            if case .items(let items) = results[index] { return items }
            return unanswered(index)
        }
    }

    private static func read(_ app: App, timeout: Float) -> AppRead {
        if let bundle = app.bundleIdentifier {
            appsCacheLock.lock()
            let refused = refusedByPID[app.pid] == bundle
            appsCacheLock.unlock()
            if refused { return .refused }
        }
        let element = AXUIElementCreateApplication(app.pid)
        // The default timeout is several seconds per app, and one busy or hung
        // app then stalls the collapse (measured: ~18s on a normal session).
        AXUIElementSetMessagingTimeout(element, timeout)
        var barValue: CFTypeRef?
        let barError = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &barValue)
        if barError == .cannotComplete { return .timedOut }
        guard barError == .success, let bar = barValue else {
            var names: CFArray?
            let namesError = AXUIElementCopyAttributeNames(element, &names)
            let refused = refusesAccessibility(attributeNames: namesError == .success ? names as? [String] : nil)
            if refused, let bundle = app.bundleIdentifier {
                appsCacheLock.lock()
                if refusedByPID.count > 400 { refusedByPID.removeAll() }
                refusedByPID[app.pid] = bundle
                appsCacheLock.unlock()
            }
            return refused ? .refused : .items([])
        }
        var childrenValue: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenValue)
        if childrenError == .cannotComplete { return .timedOut }
        guard childrenError == .success, let children = childrenValue as? [AXUIElement] else { return .items([]) }
        let isSystemOwner = app.bundleIdentifier.map(MenuBarLayoutResolver.systemItemOwners.contains) ?? false
        return .items(children.map { child in
            guard let frame = frame(of: child) else {
                return MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: .zero,
                                            isUnreadable: true, ownerName: app.name,
                                            runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)
            }
            return MenuBarInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: frame,
                                        systemIdentifier: isSystemOwner ? identifier(of: child) : nil,
                                        ownerName: app.name,
                                        runsOutsideApplicationsFolder: app.runsOutsideApplicationsFolder)
        })
    }

    // On 27.2 a system extra is a hosting view whose one child, the menu bar
    // item, carries the identifier (com.apple.menuextra.clock...).
    private static func identifier(of element: AXUIElement) -> String? {
        if let identifier = string(element, "AXIdentifier") {
            return identifier
        }
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let child = (childrenValue as? [AXUIElement])?.first else { return nil }
        return string(child, "AXIdentifier")
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    // Accessibility frames use a top-left origin, AppKit's bottom-left. Only the
    // horizontal position matters for sections, and x is the same in both.
    static func frame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }
}

/// Intervals for Instruments (os_signpost). Subsystem `com.dwarvesv.minimalbar`.
enum MenuBarPerformanceSignpost {
    private static let log = Logger(subsystem: "com.dwarvesv.minimalbar", category: "MenuBar")
    private static let signposter = OSSignposter(logger: log)

    static func beginInventory(_ kind: String, appCount: Int) -> OSSignpostIntervalState {
        signposter.beginInterval("inventory_walk",
                                 id: signposter.makeSignpostID(),
                                 "\(kind, privacy: .public) apps=\(appCount, privacy: .public)")
    }

    static func endInventory(_ state: OSSignpostIntervalState) {
        signposter.endInterval("inventory_walk", state)
    }

    static func beginCollapse() -> OSSignpostIntervalState {
        signposter.beginInterval("collapse", id: signposter.makeSignpostID())
    }

    static func endCollapse(_ state: OSSignpostIntervalState) {
        signposter.endInterval("collapse", state)
    }

    static func beginLayoutRead(_ scope: String) -> OSSignpostIntervalState {
        signposter.beginInterval("layout_read",
                                 id: signposter.makeSignpostID(),
                                 "\(scope, privacy: .public)")
    }

    static func endLayoutRead(_ state: OSSignpostIntervalState) {
        signposter.endInterval("layout_read", state)
    }
}