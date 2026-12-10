//
//  MenuBarEngineFactory.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

/// macOS 27+ only: native MenuBarClientCore visibility. Legacy separator-length
/// hiding for ≤26 was removed with the raised deployment target.
enum MenuBarEngineFactory {
    static func usesNativeEngine(osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) -> Bool {
        #if HIDDENBAR_NATIVE_VISIBILITY
        _ = osMajorVersion
        return true
        #else
        return false
        #endif
    }

    static func make(items: MenuBarItemProvider) -> MenuBarEngine {
        #if HIDDENBAR_NATIVE_VISIBILITY
        if usesNativeEngine() {
            let agentLaunches = AgentLaunchNotifications(isActive: {
                AgentLaunchNotifications.isActive(pinnedSectionsEnabled: Preferences.pinnedSectionsEnabled)
            })
            let engine = NativeVisibilityEngine(items: items,
                                                captureActivity: CaptureActivityMonitor(),
                                                runningBundleIdentifiers: {
                                                    Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                                                },
                                                runsFromApplicationsFolder: runsFromApplicationsFolder,
                                                pausesHidingForUnkeepableItems: { Preferences.pauseHidingForUnkeepableItems },
                                                defersAuthorizationPrompt: { AppStoreMigration.isAlertOnScreen },
                                                expandsWhenCaptureStarts: { Preferences.showWholeBarWhenCaptureStarts },
                                                sensitiveApps: { Preferences.presentationSensitiveApps },
                                                sectionMemory: UserDefaultsSectionMemory(),
                                                workspaceNotifications: NSWorkspace.shared.notificationCenter,
                                                pinnedSections: UserDefaultsPinnedSections(),
                                                placedSections: UserDefaultsPlacedSections(),
                                                systemSections: UserDefaultsSystemSections(),
                                                pinsSections: { Preferences.pinnedSectionsEnabled },
                                                ignoredDrags: { UserDefaultsDragLocks().bundles },
                                                agentLaunches: agentLaunches,
                                                trailingPositions: { MenuBarTrailingPositions.loadAgent() },
                                                rearrange: CommandDragWatcher())
            let catalog = MenuBarItemCatalog.shared
            engine.onUnrestrictedRead = { layout, inventory in
                ArrivalsController.shared.noteInventory(inventory)
                catalog.record(layout: layout, inventory: inventory)
            }
            engine.onLaunchRead = { layout, inventory in
                catalog.record(layout: layout, inventory: inventory)
            }
            catalog.observeLaunches(on: [NSWorkspace.shared.notificationCenter, agentLaunches])
            return engine
        }
        preconditionFailure("HIDDENBAR_NATIVE_VISIBILITY is required (macOS 27+)")
        #else
        preconditionFailure("HIDDENBAR_NATIVE_VISIBILITY is required (macOS 27+)")
        #endif
    }

    // Debug builds run from build folders, so the check is off there unless a
    // test hook turns it on. Settings reads it too, for its status card.
    static func runsFromApplicationsFolder() -> Bool {
        #if DEBUG
        if !NativeVisibilityEngine.debugChecksInstallLocation { return true }
        #endif
        return NativeVisibilityEngine.isInApplicationsFolder(Bundle.main.bundleURL)
    }

    static var usesNativeVisibility: Bool { usesNativeEngine() }
}

extension AccessibilityPermission {
    static let shared = AccessibilityPermission(needsPermission: MenuBarEngineFactory.usesNativeVisibility)
}
