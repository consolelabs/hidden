//
//  AccessibilityPermission.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit
import ApplicationServices

protocol AccessibilityTrustProviding {
    var isTrusted: Bool { get }
}

struct SystemAccessibilityTrust: AccessibilityTrustProviding {
    var isTrusted: Bool { return AXIsProcessTrusted() }
}

/// What this macOS calls the permission. Apple renames it (issues 464, 616, 658), so the name of its
/// page in System Settings stands only here. Each language uses Apple's own words for it.
enum PermissionWording: Equatable {
    case accessibility
    /// macOS 27.3 moved every app that is no assistive tool to a page of its own, with a list to confirm.
    case protectionOverride

    static func on(major: Int, minor: Int) -> PermissionWording {
        (major, minor) >= (27, 3) ? .protectionOverride : .accessibility
    }

    static let current: PermissionWording = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return on(major: version.majorVersion, minor: version.minorVersion)
    }()

    var name: String {
        switch self {
        case .accessibility: return "Accessibility".localized
        case .protectionOverride: return "System & App Protection Override".localized
        }
    }

    /// The title wherever the app asks for the permission.
    var request: String {
        switch self {
        case .accessibility: return "Hidden Bar needs Accessibility access".localized
        case .protectionOverride: return "Allow Hidden Bar to read the menu bar".localized
        }
    }

    /// The status card's text.
    var explanation: String {
        switch self {
        case .accessibility:
            return "macOS 27 lets Hidden Bar hide icons only with this permission. Nothing is hidden until you turn it on.".localized
        case .protectionOverride:
            return String(format: "macOS calls this “%@”. Click OK on each line, then Allow. Hidden Bar reads which apps are in the menu bar and opens their menus. It never reads what is on your screen.".localized, name)
        }
    }
}

// macOS 27 native hiding reads the menu-bar sections through Accessibility.
// Without the permission a collapse hides nothing and the arrow looks broken, so
// this tells the UI when to explain it, and when a grant should retry the collapse.
final class AccessibilityPermission {
    // macOS posts this when any app's Accessibility grant changes.
    static let systemChangeNotification = Notification.Name("com.apple.accessibility.api")

    private let needsPermission: Bool
    private let trust: AccessibilityTrustProviding
    private let notifications: NotificationCenter
    private let recheckDelay: TimeInterval
    private var observer: NSObjectProtocol?
    private var wasTrusted: Bool

    // Called after every system notification, once the trust value has settled.
    var onChange: (() -> Void)?
    // Called only when this app's own permission went from missing to granted.
    var onRestored: (() -> Void)?

    // The legacy engine and the App Store build never need the permission.
    init(needsPermission: Bool,
         trust: AccessibilityTrustProviding = SystemAccessibilityTrust(),
         notifications: NotificationCenter = DistributedNotificationCenter.default(),
         recheckDelay: TimeInterval = 0.5) {
        self.needsPermission = needsPermission
        self.trust = trust
        self.notifications = notifications
        self.recheckDelay = recheckDelay
        wasTrusted = !needsPermission || trust.isTrusted
        guard needsPermission else { return }
        // The trust value lags the notification slightly, hence the delay.
        observer = notifications.addObserver(forName: Self.systemChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + self.recheckDelay) { [weak self] in
                self?.recheck()
            }
        }
    }

    deinit {
        if let observer = observer { notifications.removeObserver(observer) }
    }

    var isMissing: Bool {
        return needsPermission && !trust.isTrusted
    }

    // A click on the expanded arrow cannot hide anything without the permission;
    // opening Preferences, which explains it, beats a click that does nothing.
    func arrowClickOpensPreferences(isCollapsed: Bool) -> Bool {
        return !isCollapsed && isMissing
    }

    // Other apps' grant changes post the same notification; only a change of
    // this app's own permission from missing to granted retries the collapse.
    func recheck() {
        let isTrusted = !isMissing
        let restored = !wasTrusted && isTrusted
        wasTrusted = isTrusted
        onChange?()
        if restored { onRestored?() }
    }

    // The prompt adds Hidden Bar to the Accessibility list so the user only has to
    // flip the switch; the pane opens too, because the prompt shows at most once
    // per launch and is easy to dismiss.
    static func openSystemSettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
