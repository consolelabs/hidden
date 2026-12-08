//
//  ArrivalsController.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

#if HIDDENBAR_NATIVE_VISIBILITY
import AppKit

extension Notification.Name {
    // Posted on the main thread when the waiting arrivals change (a new one, an
    // answer, a lapse). The arrow's dot and the Icons list follow it.
    static let arrivalsChanged = Notification.Name("arrivalsChanged")
}

// What the controller knows about one app, for the prompt.
struct ArrivalInfo {
    let bundle: String
    let name: String
    let icon: NSImage
    let firstSeen: Date
    let isRunning: Bool
    let iconCount: Int
}

// Runs `fire` once after `delay` seconds; the returned closure cancels it.
typealias LapseScheduler = (TimeInterval, @escaping () -> Void) -> () -> Void

// Puts the inbox's decisions to work: it listens for the catalog's arrivals,
// applies the Settings default through `PinnedSectionEdits.set` (the same write
// the Icons list makes, so the engine follows at once), keeps the questions that
// wait under `arrivalsPending`, and applies answers. No window, no banner, no
// permission: the prompt itself is drawn by ArrivalsPresenter, from the arrow.
final class ArrivalsController {
    static let shared = ArrivalsController()

    private(set) var inbox: ArrivalsInbox
    // Items per app in the latest unrestricted read: Docker Desktop shows two.
    private var iconCounts: [String: Int] = [:]

    private let store: UserDefaultsArrivalsPending
    private let center: NotificationCenter
    private let wakeCenter: NotificationCenter
    private let table: MenuBarSectionMemory
    private let choice: () -> NewAppDefault
    private let pinsSections: () -> Bool
    private let lookup: (String) -> MenuBarCatalogEntry?
    // `place` is an answer the user gave; `placeByDefault` is a section the app
    // picked for them (the new-app default, or that default on expiry). Only the
    // first is intent, so only it stops a later read from following the icon.
    private let place: (MenuBarSection, String) -> Void
    private let placeByDefault: (MenuBarSection, String) -> Void
    private let now: () -> Date
    private let schedule: LapseScheduler
    // Cancels the timer that lapses the first waiting question.
    private var cancelLapse: (() -> Void)?
    private var observer: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    // A one-shot timer on the main run loop. The run loop's clock may not count the
    // time a Mac sleeps, so the controller also checks the lapse on wake.
    static let mainRunLoopSchedule: LapseScheduler = { delay, fire in
        let timer = Timer(timeInterval: delay, repeats: false) { _ in fire() }
        timer.tolerance = min(delay * 0.1, 60)
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    init(defaults: UserDefaults = AppDefaults.store,
         center: NotificationCenter = .default,
         wakeCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
         table: MenuBarSectionMemory = UserDefaultsPinnedSections(defaults: AppDefaults.store),
         choice: @escaping () -> NewAppDefault = { Preferences.newAppDefaultSection },
         pinsSections: @escaping () -> Bool = { Preferences.pinnedSectionsEnabled },
         lookup: @escaping (String) -> MenuBarCatalogEntry? = { MenuBarItemCatalog.shared.entry(for: $0) },
         place: ((MenuBarSection, String) -> Void)? = nil,
         placeByDefault: ((MenuBarSection, String) -> Void)? = nil,
         now: @escaping () -> Date = Date.init,
         schedule: @escaping LapseScheduler = ArrivalsController.mainRunLoopSchedule) {
        self.store = UserDefaultsArrivalsPending(defaults: defaults)
        self.center = center
        self.wakeCenter = wakeCenter
        self.table = table
        self.choice = choice
        self.pinsSections = pinsSections
        self.lookup = lookup
        self.place = place ?? { section, bundle in
            PinnedSectionEdits.set(section, for: bundle, in: table, repositions: true)
        }
        self.placeByDefault = placeByDefault ?? { section, bundle in
            PinnedSectionEdits.set(section, for: bundle, in: table, byUser: false)
        }
        self.now = now
        self.schedule = schedule
        inbox = ArrivalsInbox(pending: store.bundles)
    }

    deinit {
        observer.map(center.removeObserver)
        wakeObserver.map(wakeCenter.removeObserver)
        cancelLapse?()
    }

    // Starts listening. Safe to call twice.
    func start() {
        guard observer == nil else { return }
        observer = center.addObserver(forName: .menuBarCatalogChanged, object: nil, queue: .main) { [weak self] note in
            let arrivals = note.userInfo?[MenuBarItemCatalog.arrivalsKey] as? [String] ?? []
            self?.catalogChanged(arrivals: arrivals)
        }
        // A timer set before a sleep may not count the sleep, so a wake re-checks every question.
        wakeObserver = wakeCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    var pending: [String] { inbox.pending }

    // The engine's raw read, before the catalog folds it in: how many icons each app has.
    func noteInventory(_ inventory: [MenuBarInventoryItem]) {
        var counts: [String: Int] = [:]
        for item in inventory {
            if let bundle = item.bundleIdentifier { counts[bundle, default: 0] += 1 }
        }
        iconCounts = counts
    }

    // A read found these apps for the first time (or the catalog republished the latest list).
    func catalogChanged(arrivals: [String]) {
        var next = inbox
        let placements = next.receive(arrivals, choice: choice(), pinsSections: pinsSections(), table: table.sections)
        apply(next, placements: placements, byUser: false)
    }

    // Lapsed questions, and questions about apps the user removed from the Icons list.
    // Runs at launch, when the prompt opens, when the lapse timer fires, and on wake.
    func refresh() {
        var next = inbox
        next.prune(keeping: table.sections)
        let placements = next.expire(now: now(), firstSeen: { self.lookup($0)?.firstSeen }, choice: choice(), table: table.sections)
        apply(next, placements: placements, byUser: false)
    }

    @discardableResult
    func answer(_ bundle: String, _ answer: ArrivalAnswer) -> Bool {
        var next = inbox
        guard let placement = next.answer(bundle, answer) else { return false }
        apply(next, placements: [placement], byUser: true)
        return true
    }

    func answerAll(_ answer: ArrivalAnswer) {
        var next = inbox
        let placements = next.answerAll(answer)
        apply(next, placements: placements, byUser: true)
    }

    // The waiting apps, newest first, as the prompt lists them.
    func waiting() -> [ArrivalInfo] {
        let infos = inbox.pending.map(info(for:))
        return infos.sorted { $0.firstSeen > $1.firstSeen }
    }

    func info(for bundle: String) -> ArrivalInfo {
        let count = max(iconCounts[bundle] ?? 1, 1)
        if let entry = lookup(bundle) {
            return ArrivalInfo(bundle: bundle, name: entry.name, icon: entry.icon, firstSeen: entry.firstSeen,
                               isRunning: entry.isRunning, iconCount: count)
        }
        let resolver = WorkspaceAppResolver()
        return ArrivalInfo(bundle: bundle, name: resolver.name(of: bundle) ?? bundle,
                           icon: resolver.icon(of: bundle) ?? NSWorkspace.shared.icon(for: .applicationBundle),
                           firstSeen: now(), isRunning: resolver.isRunning(bundle), iconCount: count)
    }

    private func apply(_ next: ArrivalsInbox, placements: [ArrivalsInbox.Placement], byUser: Bool) {
        let changed = next.pending != inbox.pending
        inbox = next
        if changed { store.bundles = next.pending }
        for placement in placements {
            if byUser {
                place(placement.section, placement.bundle)
            } else {
                placeByDefault(placement.section, placement.bundle)
            }
        }
        armLapseTimer()
        if changed { center.post(name: .arrivalsChanged, object: self) }
    }

    // One timer, set for the first question to lapse, so a Mac left running for days
    // still applies the default at the 24 hour mark. Every change re-arms it.
    private func armLapseTimer() {
        cancelLapse?()
        cancelLapse = nil
        guard let due = inbox.nextLapse(firstSeen: { lookup($0)?.firstSeen }) else { return }
        cancelLapse = schedule(max(due.timeIntervalSince(now()), 1)) { [weak self] in self?.refresh() }
    }

    #if DEBUG
    // `arrivals-inject <bundle>`: asks about a bundle as if a read had just found
    // it. It is placed visible, as Ask Me does.
    func debugInject(_ bundle: String) {
        var next = inbox
        next.inject(bundle)
        apply(next, placements: [ArrivalsInbox.Placement(bundle: bundle, section: .visible)], byUser: false)
    }

    var debugState: [String: Any] {
        return ["arrivalsPending": inbox.pending, "newAppDefaultSection": choice().rawValue]
    }
    #endif
}
#endif
