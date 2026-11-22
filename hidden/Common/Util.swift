//
//  Util.swift
//  vanillaClone
//
//  Created by Thanh Nguyen on 1/29/19.
//  Copyright © 2019 Console Labs. All rights reserved.
//

import AppKit
import Foundation


class Util {
    
    @discardableResult
    static func setUpAutoStart(isAutoStart: Bool, takingOver: Bool = false) -> Bool {
        // SMAppService (macOS 13+) registers the main app itself as a login item;
        // no helper app, no distributed-notification kill dance.
        return AutoStart.applyUnlessTesting(enabled: isAutoStart, takingOver: takingOver)
    }
    
    static func showPrefWindow() {
        let prefWindow = PreferencesWindowController.shared.window
        prefWindow?.bringToFront()
    }
   
}

/// Cross-instance "open Settings" for the LSUIElement agent: a second Finder
/// launch posts this, then quits in favor of the running copy.
enum AppOpenPreferences {
    static let notificationName = Notification.Name("com.dwarvesv.minimalbar.openPreferences")

    static func request() {
        DistributedNotificationCenter.default().postNotificationName(
            notificationName, object: Bundle.main.bundleIdentifier,
            userInfo: nil, deliverImmediately: true)
    }

    @discardableResult
    static func observe(_ handler: @escaping () -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: notificationName, object: nil, queue: .main) { _ in
                handler()
            }
    }
}
