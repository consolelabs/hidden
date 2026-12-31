//
//  SettingsModelTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

/// Contract: the Settings window's decisions, per build. Runs in both schemes,
/// so `SettingsBuild.current` is the App Store build in one run and the direct
/// build in the other.
/// Serves: SettingsModel.swift (tabs, status card state, auto-hide popup, preview edge).
/// Mock boundary: none; pure values.
final class SettingsModelTests: XCTestCase {

    // MARK: apps macOS hides

    // Given apps run from outside /Applications
    // When asking what the user can do
    // Then an app they put somewhere can be moved, the outer one of a nested pair, and a helper in a Library folder or a bare executable can not
    func test_hiddenByMacOS_tellsMovableAppsFromHelpers() {
        func reason(_ path: String) -> HiddenByMacOS { HiddenByMacOS(bundleURL: URL(fileURLWithPath: path, isDirectory: true)) }
        func url(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: true) }
        XCTAssertEqual(reason("/Volumes/Data/Applications/Tool.app"), .movable(url("/Volumes/Data/Applications/Tool.app")))
        XCTAssertEqual(reason("/Volumes/Data/Downloads/Tool.app/Contents/Library/LoginItems/Helper.app"), .movable(url("/Volumes/Data/Downloads/Tool.app")))
        for path in ["/Volumes/Data/Library/Application Support/iStat Menus 7/iStat Menus Status.app", "/Library/Vendor/Agent.app", "/opt/tool/bin/agent"] {
            XCTAssertEqual(reason(path), .helper(url(path)))
        }
    }

    // Given a downloaded app that Gatekeeper runs from a hidden folder, and one the user put somewhere
    // When asking whether Finder can show it
    // Then only the second one can be shown, and both can be moved
    func test_hiddenByMacOS_showsNoGatekeeperFolderInFinder() {
        let hidden = HiddenByMacOS(bundleURL: URL(fileURLWithPath: "/private/var/folders/ab/cd/T/AppTranslocation/12-34/d/Tool.app", isDirectory: true))
        let placed = HiddenByMacOS(bundleURL: URL(fileURLWithPath: "/Volumes/Data/Tool.app", isDirectory: true))
        XCTAssertFalse(hidden.canShowInFinder)
        XCTAssertTrue(placed.canShowInFinder)
        XCTAssertEqual(hidden.note, placed.note)
    }

    // Given both kinds
    // When reading the note
    // Then only the app that can be moved is told to move, and a helper names the pause switch
    func test_hiddenByMacOS_noteNamesAWayThatWorks() {
        let movable = HiddenByMacOS.movable(URL(fileURLWithPath: "/a.app")).note, helper = HiddenByMacOS.helper(URL(fileURLWithPath: "/a")).note
        XCTAssertTrue(movable.contains("Move it there"))
        XCTAssertFalse(helper.contains("Move"))
        XCTAssertTrue(helper.contains("Pause hiding"))
    }

    // Given the macOS extras
    // When reading the note and its button
    // Then it names the switch and its price, opens Advanced and has nothing for Finder; an app keeps Show in Finder
    func test_hiddenByMacOS_extrasLeadToAdvanced() {
        let extras = HiddenByMacOS.systemExtras
        XCTAssertTrue(extras.note.contains("Pause hiding") && extras.note.contains("nothing hides"))
        XCTAssertEqual(extras.buttonTitle, "Open Advanced")
        XCTAssertNil(extras.url)
        XCTAssertFalse(extras.canShowInFinder)
        XCTAssertEqual(HiddenByMacOS.movable(URL(fileURLWithPath: "/Volumes/Data/Tool.app")).buttonTitle, "Show in Finder")
    }

    // MARK: window height

    // Given no chosen height
    // When a pane is short, long, or on a small screen
    // Then the window is as tall as the pane, 720 pt, or the screen
    func test_windowHeight_untouched() {
        XCTAssertEqual(SettingsWindowHeight.height(needed: 450, chosen: 0, screen: 1000), 450)
        XCTAssertEqual(SettingsWindowHeight.height(needed: 950, chosen: 0, screen: 1000), 720)
        XCTAssertEqual(SettingsWindowHeight.height(needed: 950, chosen: 0, screen: 600), 600)
    }

    // Given a height the user dragged the window to
    // When a pane opens
    // Then the window has that height, but never less than untouched and never more than the screen
    func test_windowHeight_chosen() {
        XCTAssertEqual(SettingsWindowHeight.height(needed: 450, chosen: 900, screen: 1000), 900)
        XCTAssertEqual(SettingsWindowHeight.height(needed: 950, chosen: 900, screen: 1000), 900)
        XCTAssertEqual(SettingsWindowHeight.height(needed: 950, chosen: 500, screen: 1000), 720)
        XCTAssertEqual(SettingsWindowHeight.height(needed: 450, chosen: 900, screen: 600), 600)
        XCTAssertEqual(SettingsWindowHeight.height(needed: 450, chosen: -5, screen: 1000), 450)
    }

    // Given a large screen above a small one, and a window of the chosen height let go anywhere across the two
    // When it is fitted to the screen most of it is on, until nothing changes
    // Then one fit is enough and all of it is on that screen
    func test_windowHeight_settlesBetweenTwoScreens() {
        let screens = [CGRect(x: 0, y: 870, width: 1920, height: 1170), CGRect(x: 0, y: 0, width: 1440, height: 870)]
        func screen(of frame: CGRect) -> CGRect {
            screens.max { $0.intersection(frame).height < $1.intersection(frame).height }!
        }
        for y in stride(from: CGFloat(-300), through: 963, by: 10) {
            var frame = CGRect(x: 400, y: y, width: 640, height: 1077)
            let first = screen(of: frame)
            for _ in 0..<2 {
                let visible = screen(of: frame)
                XCTAssertEqual(visible, first, "at y \(y) the fit moved the window to the other screen")
                let height = SettingsWindowHeight.height(needed: 582, chosen: 1077, screen: visible.height)
                frame = SettingsWindowHeight.fitted(frame, to: height, in: visible)
            }
            XCTAssertTrue(first.contains(frame), "at y \(y): \(frame)")
        }
    }

    // MARK: tabs per build

    // Given this test bundle's build flags
    // When listing the Settings tabs on macOS 27 with the Icons pane registered
    // Then the direct build shows it second and the App Store build never shows it
    func test_currentBuild_tabsMatchItsFlags() {
        let tabs = SettingsTab.visibleTabs(build: .current, osMajorVersion: 27, menuBarAppsAvailable: true)
        #if HIDDENBAR_NATIVE_VISIBILITY
        XCTAssertEqual(SettingsBuild.current, .direct)
        XCTAssertEqual(tabs, [.general, .menuBarApps, .appearance, .advanced, .about])
        #else
        XCTAssertEqual(SettingsBuild.current, .appStore)
        XCTAssertEqual(tabs, [.general, .appearance, .advanced, .about])
        #endif
    }

    // Given each build, OS and registration
    // When listing the tabs
    // Then Icons needs all three: direct build, macOS 27, the pane registered
    func test_menuBarAppsTab_onlyWithPinnedSections() {
        let base: [SettingsTab] = [.general, .appearance, .advanced, .about]
        XCTAssertEqual(SettingsTab.visibleTabs(build: .direct, osMajorVersion: 27, menuBarAppsAvailable: false), base)
        XCTAssertEqual(SettingsTab.visibleTabs(build: .direct, osMajorVersion: 26, menuBarAppsAvailable: true), base)
        XCTAssertEqual(SettingsTab.visibleTabs(build: .appStore, osMajorVersion: 27, menuBarAppsAvailable: true), base)
        XCTAssertEqual(SettingsTab.visibleTabs(build: .direct, osMajorVersion: 28, menuBarAppsAvailable: true),
                       [.general, .menuBarApps, .appearance, .advanced, .about])
    }

    // MARK: status card

    // Given every combination of build, OS, install location and permission
    // When picking the status card
    // Then macOS 26 is always fine, the App Store build on 27 says so, and the
    //      direct build asks for the move before the permission
    func test_statusCard_picksTheMostBlockingState() {
        func status(_ build: SettingsBuild, _ os: Int, inApplications: Bool = true, axMissing: Bool = false,
                    blocked: Bool = false) -> SettingsStatus {
            SettingsStatus.resolve(build: build, osMajorVersion: os, runsFromApplicationsFolder: inApplications,
                                   accessibilityMissing: axMissing, hidingBlockedByOS: blocked)
        }
        XCTAssertEqual(status(.direct, 27, blocked: true), .macOSBlocksHiding, "a refusal macOS already gave beats the green card")
        XCTAssertEqual(status(.direct, 27, axMissing: true, blocked: true), .macOSBlocksHiding)
        XCTAssertEqual(status(.direct, 26, blocked: true), .working, "negative control: only macOS 27 hides natively")
        XCTAssertEqual(status(.appStore, 27, blocked: true), .appStoreOnMacOS27)
        XCTAssertEqual(status(.direct, 26, inApplications: false, axMissing: true), .working)
        XCTAssertEqual(status(.appStore, 26), .working)
        XCTAssertEqual(status(.appStore, 27), .appStoreOnMacOS27)
        XCTAssertEqual(status(.appStore, 27, inApplications: false, axMissing: true), .appStoreOnMacOS27)
        XCTAssertEqual(status(.direct, 27), .working)
        XCTAssertEqual(status(.direct, 27, axMissing: true), .needsAccessibility)
        XCTAssertEqual(status(.direct, 27, inApplications: false), .outsideApplications)
        XCTAssertEqual(status(.direct, 27, inApplications: false, axMissing: true), .outsideApplications)
        XCTAssertFalse(SettingsStatus.working.isWarning)
        XCTAssertTrue([SettingsStatus.needsAccessibility, .outsideApplications, .appStoreOnMacOS27, .macOSBlocksHiding].allSatisfy(\.isWarning))
    }

    // Given an arrow macOS gives no place
    // When the card is chosen
    // Then the note wins over the cards the user can act on, and a version that cannot hide wins over the note
    func test_statusCard_arrowNoteReplacesEveryCardButABlockedVersion() {
        func status(_ build: SettingsBuild, _ os: Int, inApplications: Bool = true, axMissing: Bool = false, blocked: Bool = false) -> SettingsStatus {
            SettingsStatus.resolve(build: build, osMajorVersion: os, runsFromApplicationsFolder: inApplications,
                                   accessibilityMissing: axMissing, hidingBlockedByOS: blocked, arrowIsMissing: true)
        }
        XCTAssertEqual(status(.direct, 27), .arrowMissing)
        XCTAssertEqual(status(.direct, 27, inApplications: false, axMissing: true), .arrowMissing)
        XCTAssertEqual(status(.direct, 27, blocked: true), .macOSBlocksHiding)
        XCTAssertEqual(status(.appStore, 27), .appStoreOnMacOS27)
        XCTAssertEqual(status(.direct, 26), .arrowMissing)
        XCTAssertEqual(status(.appStore, 26), .arrowMissing)
        XCTAssertEqual(status(.direct, 15), .working, "no Menu Bar page in System Settings before macOS 26")
        XCTAssertTrue(SettingsStatus.arrowMissing.isWarning)
    }

    // Given a Mac where no app is hidden
    // When the card is chosen
    // Then "nothing is hidden yet" stands only where "working" would, and every card of trouble still shows
    func test_statusCard_nothingHiddenCoversNoTrouble() {
        func status(_ build: SettingsBuild, _ os: Int, inApplications: Bool = true, axMissing: Bool = false,
                    blocked: Bool = false, arrowMissing: Bool = false, nothingHidden: Bool = true) -> SettingsStatus {
            SettingsStatus.resolve(build: build, osMajorVersion: os, runsFromApplicationsFolder: inApplications, accessibilityMissing: axMissing,
                                   hidingBlockedByOS: blocked, arrowIsMissing: arrowMissing, nothingIsHidden: nothingHidden)
        }
        XCTAssertEqual(status(.direct, 27), .nothingHidden)
        XCTAssertEqual(status(.direct, 26), .nothingHidden)
        XCTAssertEqual(status(.appStore, 26), .nothingHidden)
        XCTAssertEqual(status(.direct, 27, nothingHidden: false), .working)
        XCTAssertEqual(status(.appStore, 27), .appStoreOnMacOS27)
        XCTAssertEqual(status(.direct, 27, axMissing: true), .needsAccessibility)
        XCTAssertEqual(status(.direct, 27, inApplications: false), .outsideApplications)
        XCTAssertEqual(status(.direct, 27, blocked: true), .macOSBlocksHiding)
        XCTAssertEqual(status(.direct, 27, arrowMissing: true), .arrowMissing)
        XCTAssertEqual(status(.direct, 26, arrowMissing: true), .arrowMissing)
        XCTAssertFalse(SettingsStatus.nothingHidden.isWarning)
    }

    // Given Hidden Bar opened from a translocated or temporary path
    // When the status card names the folder it runs from
    // Then it says "a temporary folder", not the random folder name ("d.")
    func test_statusCard_namesATemporaryFolderPlainly() {
        let temporary = ["/private/var/folders/ab/xyz/T/AppTranslocation/1234-ABCD/d/Hidden Bar.app",
                         "/var/folders/ab/xyz/T/Hidden Bar.app",
                         "/private/tmp/x/Hidden Bar.app",
                         "/tmp/Hidden Bar.app"]
        for path in temporary {
            XCTAssertTrue(RunningFolder.isTemporary(URL(fileURLWithPath: path)), path)
            XCTAssertEqual(RunningFolder.displayName(of: URL(fileURLWithPath: path), displayName: { _ in "d." }),
                           "a temporary folder".localized, path)
        }
        let downloads = URL(fileURLWithPath: "/Users/x/Downloads/Hidden Bar.app")
        XCTAssertFalse(RunningFolder.isTemporary(downloads))
        XCTAssertEqual(RunningFolder.displayName(of: downloads, displayName: { $0 == "/Users/x/Downloads" ? "Downloads" : "?" }), "Downloads")
    }

    // MARK: preview edge

    func test_previewBoundary_followsTheEngine() {
        XCTAssertEqual(PreviewBoundary.forEngine(native: true), .arrow)
        XCTAssertEqual(PreviewBoundary.forEngine(native: false), .separator)
        XCTAssertTrue(SettingsBuild.direct.usesNativeEngine(osMajorVersion: 27))
        XCTAssertFalse(SettingsBuild.direct.usesNativeEngine(osMajorVersion: 26))
        XCTAssertFalse(SettingsBuild.appStore.usesNativeEngine(osMajorVersion: 27))
    }

    // MARK: auto-hide popup

    // Given the stored pair (isAutoHide, delay)
    // When the popup reads it
    // Then off reads as Never, each known delay as its entry, and an unknown delay as 5 seconds like the old popup
    func test_autoHide_readsTheStoredPair() {
        XCTAssertEqual(AutoHideChoice(isAutoHide: false, seconds: 30), .never)
        for delay in AutoHideChoice.delays {
            XCTAssertEqual(AutoHideChoice(isAutoHide: true, seconds: delay), .after(seconds: delay))
        }
        XCTAssertEqual(AutoHideChoice(isAutoHide: true, seconds: 7), .after(seconds: 5))
        XCTAssertEqual(AutoHideChoice.all.count, 6)
        XCTAssertEqual(AutoHideChoice.all.first, .never)
    }

    // Given each popup entry
    // When it is picked
    // Then Never turns auto-hide off and leaves the delay alone; every other entry turns it on with its delay
    func test_autoHide_writesTheSameKeysAsBefore() {
        XCTAssertEqual(AutoHideChoice.never.stored.isAutoHide, false)
        XCTAssertNil(AutoHideChoice.never.stored.seconds)
        for choice in AutoHideChoice.all.dropFirst() {
            XCTAssertTrue(choice.stored.isAutoHide)
            let seconds = try? XCTUnwrap(choice.stored.seconds)
            XCTAssertEqual(AutoHideChoice(isAutoHide: true, seconds: seconds ?? -1), choice, "round trip for \(choice)")
            XCTAssertEqual(AutoHideChoice.all[choice.index], choice)
        }
    }
}

// Settings › General › "Wait before showing".
final class HoverDelayChoiceTests: XCTestCase {
    func testTheDefaultAndZeroAreOffered() {
        XCTAssertTrue(HoverDelayChoice.delays.contains(0))
        XCTAssertTrue(HoverDelayChoice.delays.contains(HoverDelayChoice.defaultDelay))
        XCTAssertLessThan(HoverDelayChoice.defaultDelay, 0.5, "the old dwell was 0.5 s")
    }

    func testAStoredValueSelectsItsRow() {
        for (index, seconds) in HoverDelayChoice.delays.enumerated() {
            XCTAssertEqual(HoverDelayChoice.index(for: seconds), index)
        }
    }

    func testAValueOffTheListSelectsTheNearest() {
        XCTAssertEqual(HoverDelayChoice.delays[HoverDelayChoice.index(for: 0.04)], 0)
        XCTAssertEqual(HoverDelayChoice.delays[HoverDelayChoice.index(for: 0.27)], 0.3)
        XCTAssertEqual(HoverDelayChoice.delays[HoverDelayChoice.index(for: 4)], 1)
    }

    func testTitles() {
        XCTAssertEqual(HoverDelayChoice.title(for: 0), "Instantly")
        let english = Locale(identifier: "en_US")
        XCTAssertTrue(HoverDelayChoice.title(for: 0.3, locale: english).hasPrefix("0.3"))
        XCTAssertTrue(HoverDelayChoice.title(for: 1, locale: english).hasPrefix("1"))
    }
}
