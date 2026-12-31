//
//  SettingsWindowTests.swift
//  HiddenTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest
import AppKit
@testable import Hidden_Bar

/// Contract: the redesigned Settings window still reads and writes every
/// preference the old storyboard window did, under the same keys, and shows the
/// panes and status card each build should.
/// Serves: PreferencesWindowController, the four panes, StatusCardView.
/// Mock boundary: none. Real `AppDefaults.store`; every key the window can
/// write is saved in setUp and put back in tearDown.
final class SettingsWindowTests: XCTestCase {

    /// Every key the old Settings window bound to a control. Written out by
    /// hand on purpose: dropping a row from the new window fails a test here.
    static let legacyBoolKeys = [
        UserDefaults.Key.isAutoStart,                      // Start Hidden Bar when I log in
        UserDefaults.Key.isShowPreference,                 // Show preferences on launch
        UserDefaults.Key.alwaysHiddenSectionEnabled,       // Enable always hidden section
        UserDefaults.Key.useFullStatusBarOnExpandEnabled,  // Use the full MenuBar on expanding
        UserDefaults.Key.stealthExpandIconEnabled,         // Fade the arrow while collapsed
        UserDefaults.Key.hoverToExpand,                    // Expand the bar when the pointer rests...
        UserDefaults.Key.collapseWhenPointerLeaves,        // Hide when the pointer leaves the menu bar
        UserDefaults.Key.hideOnClickElsewhere,             // Hide icons when you click elsewhere
        UserDefaults.Key.revealOnScrollEnabled,            // Scroll down on the menu bar
        UserDefaults.Key.revealOnEmptyClickEnabled,        // Click empty space in the menu bar, direct only
        UserDefaults.Key.revealOnShakeEnabled,             // Shake the pointer at the top of the screen
        UserDefaults.Key.notchOverflowEnabled,             // Enable Notch Overflow (notch Macs)
        UserDefaults.Key.pauseHidingForUnkeepableItems,    // macOS 27 direct only
        UserDefaults.Key.showWholeBarWhenCaptureStarts,    // macOS 27 direct only
        UserDefaults.Key.doublePressRevealsSystemOverflow, // Also open « on a double click, macOS 27 direct only
        UserDefaults.Key.pinnedSectionsEnabled,            // Pinned sections (beta), macOS 27 direct only
        UserDefaults.Key.presentationAutoMirrorEnabled,    // Presentation mode: turn on while a display is mirrored, macOS 27 direct only
        "SUEnableAutomaticChecks",                         // Sparkle, direct only
    ]
    static let legacyOtherKeys = [
        UserDefaults.Key.isAutoHide, UserDefaults.Key.numberOfSecondForAutoHide, // checkbox + delay popup
        UserDefaults.Key.arrowStyle,                                              // arrow style popup
        UserDefaults.Key.globalKey,                                               // global shortcut
        UserDefaults.Key.findHiddenIconShortcut,                                  // Find a hidden icon shortcut, direct on macOS 27
        UserDefaultsPinnedSections.key,                                           // Icons section popups (beta)
        UserDefaultsSectionMemory.key,                                            // Where each app was last read, for the status card
        UserDefaults.Key.newAppDefaultSection,                                    // Icons: when an app adds a new icon
        UserDefaults.Key.presentationShortcut,                                    // Presentation mode shortcut, macOS 27 direct only
        UserDefaults.Key.presentationSensitiveApps,                               // Presentation mode sensitive apps, macOS 27 direct only
        UserDefaults.Key.rightClickAction,                                        // Advanced: right-click on the arrow
        UserDefaults.Key.hoverToExpandDelay,                                      // Wait before showing popup
        UserDefaults.Key.settingsWindowHeight,                                    // The height the window was dragged to
    ]

    private var saved: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for key in Self.legacyBoolKeys + Self.legacyOtherKeys {
            saved[key] = AppDefaults.store.object(forKey: key)
        }
        // The app registers the pane at launch; each test decides.
        MenuBarAppsPane.makeViewController = nil
    }

    override func tearDown() {
        for key in Self.legacyBoolKeys + Self.legacyOtherKeys {
            if let value = saved[key] {
                AppDefaults.store.set(value, forKey: key)
            } else {
                AppDefaults.store.removeObject(forKey: key)
            }
        }
        MenuBarAppsPane.makeViewController = nil
        windows.removeAll()
        super.tearDown()
    }

    // The fullest window: direct build on macOS 27 on a Mac with a notch.
    private func fullContext(_ status: SettingsStatus? = .working) -> SettingsContext {
        var context = SettingsContext.live
        context.build = .direct
        context.osMajorVersion = 27
        context.hasNotch = true
        context.statusOverride = status
        return context
    }

    /// The panes are the controls' targets; keep their window controller alive for the test.
    private var windows: [PreferencesWindowController] = []

    private func allViews(_ controller: PreferencesWindowController) -> [NSView] {
        windows.append(controller)
        return controller.tabs.flatMap { Self.subviews(of: controller.pane($0).view) }
    }

    private static func subviews(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { subviews(of: $0) }
    }

    private func control(_ key: String, in views: [NSView]) -> NSControl? {
        views.compactMap { $0 as? NSControl }.first { $0.identifier?.rawValue == key }
    }

    /// A click as the user makes it: the switch flips, then sends its action.
    private func click(_ control: NSControl) {
        if let toggle = control as? NSSwitch {
            toggle.state = toggle.state == .on ? .off : .on
            toggle.sendAction(toggle.action, to: toggle.target)
        } else {
            control.performClick(nil)
        }
    }

    // MARK: pref keys

    // Given the fullest Settings window
    // When clicking the control bound to each old on/off key, twice
    // Then the stored value flips and flips back, under the same key as before
    func test_everyOldSwitch_stillWritesItsKey() {
        let views = allViews(PreferencesWindowController(context: fullContext()))
        // The notch switch does not exist on macOS 27; its own test covers it.
        for key in Self.legacyBoolKeys where key != UserDefaults.Key.notchOverflowEnabled {
            guard let toggle = control(key, in: views) else {
                XCTFail("no control writes \(key) any more")
                continue
            }
            let before = AppDefaults.store.bool(forKey: key)
            click(toggle)
            XCTAssertEqual(AppDefaults.store.bool(forKey: key), !before, "\(key) did not change")
            XCTAssertEqual((toggle as? NSSwitch)?.state == .on, !before, "\(key) switch shows the wrong state")
            click(toggle)
            XCTAssertEqual(AppDefaults.store.bool(forKey: key), before, "\(key) did not change back")
        }
    }

    // Given the "Hide icons again" popup
    // When picking a delay, then Never
    // Then the delay sets isAutoHide and numberOfSecondForAutoHide, and Never turns
    //      auto-hide off but keeps the delay, as the old checkbox did
    func test_hideIconsAgain_writesTheOldPair() throws {
        let views = allViews(PreferencesWindowController(context: fullContext()))
        let popup = try XCTUnwrap(control(UserDefaults.Key.isAutoHide, in: views) as? NSPopUpButton)

        popup.selectItem(at: AutoHideChoice.after(seconds: 30).index)
        popup.sendAction(popup.action, to: popup.target)
        XCTAssertTrue(AppDefaults.store.bool(forKey: UserDefaults.Key.isAutoHide))
        XCTAssertEqual(AppDefaults.store.double(forKey: UserDefaults.Key.numberOfSecondForAutoHide), 30)

        popup.selectItem(at: AutoHideChoice.never.index)
        popup.sendAction(popup.action, to: popup.target)
        XCTAssertFalse(AppDefaults.store.bool(forKey: UserDefaults.Key.isAutoHide))
        XCTAssertEqual(AppDefaults.store.double(forKey: UserDefaults.Key.numberOfSecondForAutoHide), 30)

        // The menu's toggle writes isAutoHide elsewhere; the popup follows.
        Preferences.isAutoHide = true
        XCTAssertEqual(popup.indexOfSelectedItem, AutoHideChoice.after(seconds: 30).index)
    }

    // Given the "Wait before showing" popup, in each build
    // When picking each wait
    // Then hoverToExpandDelay stores it, a value set elsewhere selects the nearest row
    //      without being rewritten, and the popup is off while hover to expand is off
    func test_hoverDelayPopup_writesItsKeyAndFollowsHover() throws {
        var appStore = fullContext()
        appStore.build = .appStore
        for context in [fullContext(), appStore] {
            Preferences.hoverToExpand = true
            let views = allViews(PreferencesWindowController(context: context))
            let popup = try XCTUnwrap(control(UserDefaults.Key.hoverToExpandDelay, in: views) as? NSPopUpButton)
            XCTAssertEqual(popup.numberOfItems, HoverDelayChoice.delays.count)
            XCTAssertEqual(popup.itemTitle(at: 0), "Instantly")
            XCTAssertTrue(popup.isEnabled)

            for (index, seconds) in HoverDelayChoice.delays.enumerated() {
                popup.selectItem(at: index)
                popup.sendAction(popup.action, to: popup.target)
                XCTAssertEqual(AppDefaults.store.double(forKey: UserDefaults.Key.hoverToExpandDelay), seconds)
                XCTAssertEqual(Preferences.hoverToExpandDelay, seconds)
            }

            // Set from the command line: the nearest row shows, the stored value stays.
            AppDefaults.store.set(0.27, forKey: UserDefaults.Key.hoverToExpandDelay)
            NotificationCenter.default.post(name: .prefsChanged, object: nil)
            XCTAssertEqual(popup.indexOfSelectedItem, HoverDelayChoice.delays.firstIndex(of: 0.3))
            XCTAssertEqual(AppDefaults.store.double(forKey: UserDefaults.Key.hoverToExpandDelay), 0.27)

            Preferences.hoverToExpand = false
            XCTAssertFalse(popup.isEnabled, "the wait means nothing with hover to expand off")
        }
    }

    // Given the "Hide icons when you click elsewhere" switch, in each build
    // When nothing is stored, and when it is clicked
    // Then it is off, the click turns the pref on, and it stands right under "Hide icons again"
    func test_hideOnClickElsewhereSwitch_inEveryBuild() throws {
        var appStore = fullContext()
        appStore.build = .appStore
        for context in [fullContext(), appStore] {
            AppDefaults.store.removeObject(forKey: UserDefaults.Key.hideOnClickElsewhere)
            let views = allViews(PreferencesWindowController(context: context))
            let toggle = try XCTUnwrap(control(UserDefaults.Key.hideOnClickElsewhere, in: views) as? NSSwitch)
            XCTAssertEqual(toggle.state, .off)
            click(toggle)
            XCTAssertTrue(Preferences.hideOnClickElsewhere)
            let texts = views.compactMap { ($0 as? NSTextField)?.stringValue }
            let titles = ["Hide icons again", "Hide icons when you click elsewhere", "Always-hidden section"].map { texts.firstIndex(of: $0) }
            XCTAssertFalse(titles.contains(nil))
            XCTAssertEqual(titles.compactMap { $0 }.sorted(), titles.compactMap { $0 })
        }
    }

    // Given the "Hide when the pointer leaves the menu bar" switch, in each build
    // When it is clicked, and when the pref changes elsewhere
    // Then collapseWhenPointerLeaves follows the click, the switch follows the pref,
    //      and it stays usable with hover to expand off
    func test_collapseWhenPointerLeavesSwitch_inEveryBuild() throws {
        var appStore = fullContext()
        appStore.build = .appStore
        for context in [fullContext(), appStore] {
            Preferences.hoverToExpand = false
            Preferences.collapseWhenPointerLeaves = false
            let views = allViews(PreferencesWindowController(context: context))
            let toggle = try XCTUnwrap(control(UserDefaults.Key.collapseWhenPointerLeaves, in: views) as? NSSwitch)
            XCTAssertEqual(toggle.state, .off)
            XCTAssertTrue(toggle.isEnabled)
            click(toggle)
            XCTAssertTrue(Preferences.collapseWhenPointerLeaves)
            Preferences.collapseWhenPointerLeaves = false
            XCTAssertEqual(toggle.state, .off, "the switch follows a change made elsewhere")
            let texts = views.compactMap { ($0 as? NSTextField)?.stringValue }
            XCTAssertTrue(texts.contains("Hide when the pointer leaves the menu bar"))
            XCTAssertTrue(texts.contains("Waits while a menu from an icon is open."))
        }
    }

    // Given a notch Mac on macOS 26, then on macOS 27
    // When building the Advanced pane
    // Then the notch switch writes its old key on 26 and is absent on 27
    func test_notchSwitch_existsOnlyBeforeMacOS27() {
        var context = fullContext()
        context.build = .appStore
        context.osMajorVersion = 26
        let old = allViews(PreferencesWindowController(context: context))
        let toggle = control(UserDefaults.Key.notchOverflowEnabled, in: old)
        XCTAssertNotNil(toggle, "macOS 26 keeps the notch switch")
        if let toggle {
            let before = AppDefaults.store.bool(forKey: UserDefaults.Key.notchOverflowEnabled)
            click(toggle)
            XCTAssertEqual(AppDefaults.store.bool(forKey: UserDefaults.Key.notchOverflowEnabled), !before)
        }

        context.osMajorVersion = 27
        XCTAssertNil(control(UserDefaults.Key.notchOverflowEnabled, in: allViews(PreferencesWindowController(context: context))),
                     "macOS 27 never hides icons behind the notch, so no switch")
    }

    // Given the OS major version and whether the screen has a notch
    // When asking whether notch overflow applies
    // Then it does only on a notch before macOS 27
    func test_notchOverflowSupport_gate() {
        XCTAssertTrue(NotchOverflowSupport.isAvailable(osMajorVersion: 26, hasNotch: true))
        XCTAssertTrue(NotchOverflowSupport.isAvailable(osMajorVersion: 14, hasNotch: true))
        XCTAssertFalse(NotchOverflowSupport.isAvailable(osMajorVersion: 26, hasNotch: false))
        XCTAssertFalse(NotchOverflowSupport.isAvailable(osMajorVersion: 27, hasNotch: true))
        XCTAssertFalse(NotchOverflowSupport.isAvailable(osMajorVersion: 28, hasNotch: true))
        XCTAssertFalse(NotchOverflowSupport.isAvailable(osMajorVersion: 27, hasNotch: false))
    }

    // Given the Advanced pane, in the App Store build on macOS 26 and the direct build on macOS 27
    // When picking "Show always-hidden icons", then "Show menu" in "Right-click on the arrow"
    // Then rightClickAction stores each choice, the popup starts on Show menu when nothing is
    //      stored, and the caption says how to reach what right-click no longer does
    func test_advanced_rightClickPopupWritesItsKey() throws {
        var old = fullContext()
        old.build = .appStore
        old.osMajorVersion = 26
        for context in [old, fullContext()] {
            AppDefaults.store.removeObject(forKey: UserDefaults.Key.rightClickAction)
            let pane = AdvancedSettingsViewController(context: context)
            let popup = try XCTUnwrap(control(UserDefaults.Key.rightClickAction, in: Self.subviews(of: pane.view)) as? NSPopUpButton)
            func captions() -> [String] { Self.subviews(of: pane.view).compactMap { ($0 as? NSTextField)?.stringValue } }

            XCTAssertEqual(popup.itemTitles, ["Show menu", "Show always-hidden icons"])
            XCTAssertEqual(popup.indexOfSelectedItem, 0)
            XCTAssertTrue(captions().contains(AdvancedSettingsViewController.rightClickCaption(for: .showMenu)))
            for choice in [RightClickAction.showAlwaysHidden, .showMenu] {
                popup.selectItem(at: RightClickAction.allCases.firstIndex(of: choice)!)
                popup.sendAction(popup.action, to: popup.target)
                XCTAssertEqual(AppDefaults.store.string(forKey: UserDefaults.Key.rightClickAction), choice.rawValue)
                XCTAssertEqual(Preferences.rightClickAction, choice)
                let shown = captions()
                XCTAssertTrue(shown.contains(AdvancedSettingsViewController.rightClickCaption(for: choice)), "\(choice) caption missing")
                for other in RightClickAction.allCases where other != choice {
                    XCTAssertFalse(shown.contains(AdvancedSettingsViewController.rightClickCaption(for: other)), "\(other) caption still shown")
                }
            }

            // Set elsewhere (defaults write), the popup follows.
            Preferences.rightClickAction = .showAlwaysHidden
            XCTAssertEqual(popup.indexOfSelectedItem, 1)
        }
    }

    // Given the Appearance tiles
    // When clicking each
    // Then arrowStyle stores that style's name, as the old popup did
    func test_arrowTiles_writeArrowStyle() {
        let views = allViews(PreferencesWindowController(context: fullContext()))
        for style in ArrowStyle.allCases {
            guard let tile = control(AppearanceSettingsViewController.tileIdentifierPrefix + style.rawValue, in: views) else {
                XCTFail("no tile for \(style)")
                continue
            }
            click(tile)
            XCTAssertEqual(AppDefaults.store.string(forKey: UserDefaults.Key.arrowStyle), style.rawValue)
            XCTAssertTrue((tile as? ArrowStyleTile)?.isSelected ?? false)
        }
    }

    // Given a stored global shortcut
    // When the window loads, then the shortcut is cleared
    // Then the recorder shows it, and clearing removes globalKey
    func test_shortcutRecorder_readsAndClearsGlobalKey() throws {
        let key = GlobalKeybindPreferences(function: false, control: false, command: true, shift: true, option: false,
                                           capsLock: false, carbonFlags: 0, characters: "k", keyCode: 40)
        Preferences.globalKey = key
        let controller = PreferencesWindowController(context: fullContext())
        let views = allViews(controller)
        let recorder = try XCTUnwrap(control(UserDefaults.Key.globalKey, in: views) as? NSButton)
        XCTAssertEqual(recorder.title, key.description)

        let general = try XCTUnwrap(controller.pane(.general) as? PreferencesViewController)
        general.shortcutRecorder.clear()
        XCTAssertNil(AppDefaults.store.object(forKey: UserDefaults.Key.globalKey).flatMap { $0 as? Data }
            .flatMap { try? JSONDecoder().decode(GlobalKeybindPreferences.self, from: $0) })
    }

    // Given every tab of the fullest window, with three apps in the Icons list and a stored shortcut
    // When VoiceOver reads the controls that show
    // Then each has a name that no other control of its tab has, and the chosen arrow style says so
    func test_everyTab_namesEachControlForVoiceOver() throws {
        Preferences.globalKey = GlobalKeybindPreferences(function: false, control: false, command: true, shift: true, option: false,
                                                         capsLock: false, carbonFlags: 0, characters: "k", keyCode: 40)
        Preferences.arrowStyle = .chevron
        var context = fullContext()
        context.menuBarAppsAvailable = true
        let store = FakeAppsStore(bundles: ["com.test.a", "com.test.b", "com.test.gone"], running: ["com.test.a", "com.test.b"])
        store.reasons = ["com.test.b": .helper(URL(fileURLWithPath: "/Volumes/Data/Tool.app", isDirectory: true))]
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context, store: store) }
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        XCTAssertEqual(controller.tabs.count, 5)
        for tab in controller.tabs {
            var seen: [String: String] = [:]
            for control in Self.subviews(of: controller.pane(tab).view).compactMap({ $0 as? NSControl })
            where !control.isHidden && !(control is NSTextField || control is NSImageView || control is NSScroller) {
                let what = control.identifier?.rawValue ?? "\(type(of: control))"
                guard let name = control.accessibilityLabel(), !name.isEmpty else {
                    XCTFail("\(tab): \(what) has no name")
                    continue
                }
                if let other = seen.updateValue(what, forKey: name) { XCTFail("\(tab): \(what) and \(other) are both \"\(name)\"") }
            }
        }
        let general = try XCTUnwrap(controller.pane(.general) as? PreferencesViewController)
        XCTAssertEqual(general.shortcutRecorder.button.accessibilityLabel(), "Keyboard shortcut: " + general.shortcutRecorder.button.title)
        general.shortcutRecorder.clear()
        XCTAssertEqual(general.shortcutRecorder.button.accessibilityLabel(), "Keyboard shortcut: Set Shortcut")
        let tiles = try XCTUnwrap(controller.pane(.appearance) as? AppearanceSettingsViewController).tiles
        XCTAssertEqual(tiles.map { $0.cell?.accessibilityValue() as? Int }, tiles.map { $0.style == .chevron ? 1 : 0 })
        XCTAssertEqual(tiles.map { $0.cell?.accessibilityRole() }, tiles.map { _ in .radioButton })
    }

    // Given the window built for each build
    // When looking for the controls that only one build has
    // Then the App Store build has no macOS 27 rows, no updater and no Check for Updates
    func test_appStoreBuild_hidesDirectOnlyRows() {
        var context = fullContext()
        context.build = .appStore
        let views = allViews(PreferencesWindowController(context: context))
        for key in [UserDefaults.Key.pauseHidingForUnkeepableItems, UserDefaults.Key.showWholeBarWhenCaptureStarts,
                    UserDefaults.Key.doublePressRevealsSystemOverflow, UserDefaults.Key.pinnedSectionsEnabled,
                    UserDefaults.Key.revealOnEmptyClickEnabled, UserDefaults.Key.newAppDefaultSection,
                    UserDefaults.Key.findHiddenIconShortcut, UserDefaults.Key.presentationAutoMirrorEnabled,
                    UserDefaults.Key.presentationShortcut, UserDefaults.Key.presentationSensitiveApps,
                    "SUEnableAutomaticChecks"] {
            XCTAssertNil(control(key, in: views), "\(key) shows in the App Store build")
        }
        // Scroll and shake need no Accessibility, so the App Store build keeps them.
        XCTAssertNotNil(control(UserDefaults.Key.revealOnScrollEnabled, in: views))
        XCTAssertNotNil(control(UserDefaults.Key.revealOnShakeEnabled, in: views))
        XCTAssertNil(control(AboutViewController.checkForUpdatesIdentifier.rawValue, in: views))
        let texts = views.compactMap { ($0 as? NSTextField)?.stringValue } + views.compactMap { ($0 as? NSButton)?.title }
        XCTAssertFalse(texts.contains { $0.localizedCaseInsensitiveContains("Direct Version") }, "App Store build links the direct version")
        XCTAssertNotNil(control(AboutViewController.checkForUpdatesIdentifier.rawValue,
                                in: allViews(PreferencesWindowController(context: fullContext()))))
    }

    // Given a fresh install
    // Then a double press or double click only toggles, as before: opening « is opt-in
    func test_doublePressRevealsSystemOverflow_isOffUnlessSet() {
        AppDefaults.store.removeObject(forKey: UserDefaults.Key.doublePressRevealsSystemOverflow)
        XCTAssertFalse(Preferences.doublePressRevealsSystemOverflow)
    }

    // MARK: tabs

    // Given the Icons slot empty, then filled
    // When the window builds its toolbar
    // Then the tab appears only once the slot is filled, in second place
    func test_menuBarAppsTab_appearsWhenRegistered() {
        XCTAssertEqual(PreferencesWindowController(context: fullContext()).tabs, [.general, .appearance, .advanced, .about])

        MenuBarAppsPane.makeViewController = { NSViewController(nibName: nil, bundle: nil) }
        var context = fullContext()
        context.menuBarAppsAvailable = MenuBarAppsPane.makeViewController != nil
        let controller = PreferencesWindowController(context: context)
        XCTAssertEqual(controller.tabs, [.general, .menuBarApps, .appearance, .advanced, .about])
        XCTAssertNil(controller.window?.toolbar, "a toolbar brings back the glass item platters")
        XCTAssertEqual((0..<controller.tabControl.segmentCount).map { controller.tabControl.label(forSegment: $0) },
                       controller.tabs.map { $0.titleKey.localized })
    }

    // Given the pinned sections beta with two known apps
    // When picking a section in an app's popup, then clicking Reset, answering Cancel, then Show All Apps
    // Then the table under the pinnedSections key follows, only Show All Apps resets it, and a second Reset asks nothing
    func test_menuBarApps_popupsAndResetWriteThePinnedTable() throws {
        AppDefaults.store.set(true, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        AppDefaults.store.set(["com.test.a": MenuBarSection.hidden.rawValue, "com.test.b": MenuBarSection.visible.rawValue],
                                  forKey: UserDefaultsPinnedSections.key)
        var context = fullContext()
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let views = Self.subviews(of: controller.pane(.menuBarApps).view)

        let popup = try XCTUnwrap(control(MenuBarAppsSettingsViewController.popupIdentifier(for: "com.test.a"), in: views) as? NSPopUpButton)
        XCTAssertEqual(popup.selectedItem?.tag, MenuBarSection.hidden.rawValue)
        popup.selectItem(withTag: MenuBarSection.alwaysHidden.rawValue)
        popup.sendAction(popup.action, to: popup.target)
        XCTAssertEqual(AppDefaults.store.dictionary(forKey: UserDefaultsPinnedSections.key) as? [String: Int],
                       ["com.test.a": MenuBarSection.alwaysHidden.rawValue, "com.test.b": MenuBarSection.visible.rawValue])

        let views2 = Self.subviews(of: controller.pane(.menuBarApps).view)
        let reset = try XCTUnwrap(views2.compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "pinnedSectionsReset" })
        let pane = try XCTUnwrap(controller.pane(.menuBarApps) as? MenuBarAppsSettingsViewController)
        controller.select(.menuBarApps, animate: false)
        var answers: [NSApplication.ModalResponse] = [.alertSecondButtonReturn, .alertFirstButtonReturn]
        var asked: [String] = []
        pane.ask = { alert, window, done in
            XCTAssertTrue(window === controller.window)
            asked.append(alert.informativeText)
            done(answers.removeFirst())
        }
        let stored = { AppDefaults.store.dictionary(forKey: UserDefaultsPinnedSections.key) as? [String: Int] }
        reset.performClick(nil)
        XCTAssertEqual(stored(), ["com.test.a": MenuBarSection.alwaysHidden.rawValue, "com.test.b": 0], "Cancel loses nothing")
        reset.performClick(nil)
        XCTAssertEqual(stored(), ["com.test.a": 0, "com.test.b": 0])
        XCTAssertEqual(asked, Array(repeating: "The section you picked for 1 app is lost. You can't undo this.".localized, count: 2),
                       "only the app that is not Visible counts")

        let again = try XCTUnwrap(control("pinnedSectionsReset", in: Self.subviews(of: pane.view)) as? NSButton)
        again.performClick(nil)
        XCTAssertEqual(asked.count, 2, "every app is Visible: nothing to ask")
    }

    // Given the question before a reset of 3 apps
    // When pressing Return, then Escape
    // Then both press Cancel, and never Show All Apps
    func test_menuBarApps_resetQuestion_returnAndEscapeAreCancel() throws {
        let alert = MenuBarAppsSettingsViewController.resetQuestion(lost: 3)
        XCTAssertEqual(alert.buttons.map(\.title), ["Show All Apps".localized, "Cancel".localized])
        XCTAssertTrue(alert.informativeText.contains("3"))
        let pressed = ButtonPresses()
        for button in alert.buttons {
            button.target = pressed
            button.action = #selector(ButtonPresses.press(_:))
        }
        for (key, code) in [("\r", UInt16(36)), ("\u{1b}", 53)] {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                       windowNumber: alert.window.windowNumber, context: nil, characters: key,
                                                       charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            XCTAssertTrue(alert.window.performKeyEquivalent(with: event))
        }
        XCTAssertEqual(pressed.titles, ["Cancel".localized, "Cancel".localized])
    }

    // Given a running app, one that is not, and the macOS extras row (never an app)
    // When the Icons pane builds
    // Then only the app that is not running says so and offers Remove; Remove goes to the store
    func test_menuBarApps_removeIsOfferedOnlyForAppsNotRunning() throws {
        let store = FakeAppsStore(bundles: ["com.test.run", "com.test.gone", MenuBarLayoutResolver.systemExtrasBundle], running: ["com.test.run"])
        let pane = MenuBarAppsSettingsViewController(context: fullContext(), store: store)
        let views = Self.subviews(of: pane.view)
        func remove(_ bundle: String) -> NSControl? {
            control(MenuBarAppsSettingsViewController.removeIdentifier(for: bundle), in: views)
        }
        XCTAssertNil(remove("com.test.run"))
        XCTAssertNil(remove(MenuBarLayoutResolver.systemExtrasBundle))
        let button = try XCTUnwrap(remove("com.test.gone") as? NSButton)
        XCTAssertEqual(button.title, "Remove".localized)
        XCTAssertEqual(button.accessibilityLabel(), "Remove".localized + " com.test.gone")
        XCTAssertFalse(button.isBordered, "a link in the caption line, so the controls column is the same on every row")
        XCTAssertEqual(views.compactMap { ($0 as? NSTextField)?.stringValue }.filter { $0.hasPrefix("Not running".localized) }.count, 1)
        pane.view.layoutSubtreeIfNeeded()
        let sectionPopups = views.compactMap { $0 as? NSPopUpButton }.filter { $0.identifier?.rawValue != UserDefaults.Key.newAppDefaultSection }
        let edges = Set(sectionPopups.map { $0.superview?.frame.minX ?? 0 })
        XCTAssertEqual(edges.count, 1, "the controls column starts at the same x on every row")
        XCTAssertGreaterThan(edges.first ?? 0, 0, "the pane was laid out")
        XCTAssertEqual(store.runningReads, 1, "the running set is read once per rebuild, not per row")

        button.performClick(nil)
        XCTAssertEqual(store.removed, ["com.test.gone"])
    }

    // Given a pane built while an app runs
    // When the app quits and the pane appears again, then appears again with nothing changed
    // Then the first appearance gives the row its Remove button and the second keeps the same rows
    func test_menuBarApps_aQuitAppUpdatesItsRowOnTheNextAppearance() throws {
        let store = FakeAppsStore(bundles: ["com.test.a", "com.test.b"], running: ["com.test.a", "com.test.b"])
        let pane = MenuBarAppsSettingsViewController(context: fullContext(), store: store)
        let removeA = MenuBarAppsSettingsViewController.removeIdentifier(for: "com.test.a")
        XCTAssertNil(control(removeA, in: Self.subviews(of: pane.view)))

        store.running = ["com.test.b"]
        pane.viewWillAppear()
        let button = try XCTUnwrap(control(removeA, in: Self.subviews(of: pane.view)))

        pane.viewWillAppear()
        XCTAssertTrue(control(removeA, in: Self.subviews(of: pane.view)) === button, "nothing changed: the rows are not rebuilt")
        XCTAssertEqual(store.runningReads, 3, "one read per appearance")
    }

    // Given the Icons pane
    // When picking Ask Me, then Hide It, then Show It in "When an app adds a new icon"
    // Then newAppDefaultSection holds 0, 2, 1, and the popup starts on Show It when nothing is stored
    func test_menuBarApps_newAppPopupWritesItsKey() throws {
        AppDefaults.store.set(true, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        AppDefaults.store.removeObject(forKey: UserDefaults.Key.newAppDefaultSection)
        var context = fullContext()
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let views = Self.subviews(of: controller.pane(.menuBarApps).view)
        let popup = try XCTUnwrap(control(UserDefaults.Key.newAppDefaultSection, in: views) as? NSPopUpButton)

        XCTAssertEqual(popup.selectedItem?.tag, NewAppDefault.show.rawValue)
        XCTAssertEqual(popup.itemTitles, ["Ask Me", "Show It", "Hide It"])
        for choice in [NewAppDefault.ask, .hide, .show] {
            popup.selectItem(withTag: choice.rawValue)
            popup.sendAction(popup.action, to: popup.target)
            XCTAssertEqual(AppDefaults.store.integer(forKey: UserDefaults.Key.newAppDefaultSection), choice.rawValue)
            XCTAssertEqual(Preferences.newAppDefaultSection, choice)
        }
    }

    // Given the Icons pane
    // When picking each option in the new-app popup
    // Then the caption under the title describes that option
    func test_menuBarApps_newAppCaptionFollowsTheSelectedOption() throws {
        AppDefaults.store.set(true, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        AppDefaults.store.removeObject(forKey: UserDefaults.Key.newAppDefaultSection)
        let pane = MenuBarAppsSettingsViewController(context: fullContext())
        let views = Self.subviews(of: pane.view)
        let popup = try XCTUnwrap(control(UserDefaults.Key.newAppDefaultSection, in: views) as? NSPopUpButton)
        func captions() -> [String] { Self.subviews(of: pane.view).compactMap { ($0 as? NSTextField)?.stringValue } }

        XCTAssertTrue(captions().contains(MenuBarAppsSettingsViewController.newAppCaption(for: .show)))
        for choice in [NewAppDefault.ask, .hide, .show] {
            popup.selectItem(withTag: choice.rawValue)
            popup.sendAction(popup.action, to: popup.target)
            let shown = captions()
            XCTAssertTrue(shown.contains(MenuBarAppsSettingsViewController.newAppCaption(for: choice)), "\(choice) caption missing")
            for other in [NewAppDefault.ask, .show, .hide] where other != choice {
                XCTAssertFalse(shown.contains(MenuBarAppsSettingsViewController.newAppCaption(for: other)), "\(other) caption still shown")
            }
        }
        XCTAssertEqual(Set([NewAppDefault.ask, .show, .hide].map(MenuBarAppsSettingsViewController.newAppCaption)).count, 3)
    }

    // Given a stored value outside 0 to 2, or none
    // Then the preference reads as Show It, the 1.12 behavior
    func test_newAppDefaultReadsShowItUnlessSet() {
        AppDefaults.store.removeObject(forKey: UserDefaults.Key.newAppDefaultSection)
        XCTAssertEqual(Preferences.newAppDefaultSection, .show)
        AppDefaults.store.set(9, forKey: UserDefaults.Key.newAppDefaultSection)
        XCTAssertEqual(Preferences.newAppDefaultSection, .show)
        AppDefaults.store.set(0, forKey: UserDefaults.Key.newAppDefaultSection)
        XCTAssertEqual(Preferences.newAppDefaultSection, .ask)
    }

    // Given the beta off
    // Then the new-app popup is there but cannot be changed (nothing places a new app)
    func test_menuBarApps_newAppPopupIsDisabledWithPinnedSectionsOff() throws {
        AppDefaults.store.set(false, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        var context = fullContext()
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let popup = try XCTUnwrap(control(UserDefaults.Key.newAppDefaultSection,
                                          in: Self.subviews(of: controller.pane(.menuBarApps).view)) as? NSPopUpButton)

        XCTAssertFalse(popup.isEnabled)
    }

    // Given two apps waiting for an answer and two that are settled
    // When the Icons pane builds
    // Then the waiting ones come first, each with a NEW tag, and the settled ones have none
    func test_menuBarApps_undecidedAppsSitFirstWithANewTag() {
        let waitingKey = UserDefaultsArrivalsPending.key
        let before = AppDefaults.store.object(forKey: waitingKey)
        addTeardownBlock {
            if let before { AppDefaults.store.set(before, forKey: waitingKey) } else { AppDefaults.store.removeObject(forKey: waitingKey) }
        }
        AppDefaults.store.set(true, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        AppDefaults.store.set(["com.test.a": 0, "com.test.b": 1, "com.test.z": 0, "com.test.y": 0], forKey: UserDefaultsPinnedSections.key)
        AppDefaults.store.set(["com.test.z", "com.test.y"], forKey: waitingKey)
        let pane = MenuBarAppsSettingsViewController(context: fullContext())
        let views = Self.subviews(of: pane.view)

        XCTAssertEqual(views.filter { $0 is NewTag }.count, 2)
        let prefix = UserDefaultsPinnedSections.key + "."
        let order = views.compactMap { ($0 as? NSPopUpButton)?.identifier?.rawValue }
            .filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        XCTAssertEqual(order, ["com.test.y", "com.test.z", "com.test.a", "com.test.b"])
        XCTAssertTrue(views.contains { ($0 as? NSTextField)?.stringValue.hasPrefix("Not chosen yet".localized) == true })
        XCTAssertEqual(UserDefaults.Key.arrivalsPending, waitingKey)
    }

    // Given the beta off
    // When opening Icons
    // Then it says so and lists no app
    func test_menuBarApps_offShowsNoList() {
        AppDefaults.store.set(false, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        AppDefaults.store.set(["com.test.a": MenuBarSection.hidden.rawValue], forKey: UserDefaultsPinnedSections.key)
        var context = fullContext()
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let views = Self.subviews(of: controller.pane(.menuBarApps).view)
        XCTAssertNil(control(MenuBarAppsSettingsViewController.popupIdentifier(for: "com.test.a"), in: views))
        XCTAssertTrue(views.contains { ($0 as? NSTextField)?.stringValue == "Pinned sections is off".localized })
    }

    // Given two running apps macOS hides, one set to Visible and one to Always hidden, and one it does not
    // When the Icons list lays out, and again after the reason is gone
    // Then their rows have a labelled mark and controls that are off, no section is written, and the stored sections come back
    func test_menuBarApps_rowOfAnAppMacOSHidesIsLocked() throws {
        let store = FakeAppsStore(bundles: ["com.test.a", "com.test.b", "com.test.c"], running: ["com.test.a", "com.test.b", "com.test.c"])
        store.sections = ["com.test.b": .alwaysHidden]
        let app = URL(fileURLWithPath: "/Volumes/Data/Tool.app", isDirectory: true)
        store.reasons = ["com.test.a": .movable(app), "com.test.b": .helper(app)]
        let pane = MenuBarAppsSettingsViewController(context: fullContext(), store: store)
        func popup(_ bundle: String) throws -> NSPopUpButton {
            try XCTUnwrap(control(MenuBarAppsSettingsViewController.popupIdentifier(for: bundle), in: Self.subviews(of: pane.view)) as? NSPopUpButton)
        }
        func isOn(_ bundle: String) throws -> [Bool] {
            let views = Self.subviews(of: pane.view)
            let lock = try XCTUnwrap(control(MenuBarAppsSettingsViewController.lockIdentifier(for: bundle), in: views))
            return [try popup(bundle).isEnabled, lock.isEnabled, control(MenuBarAppsSettingsViewController.markIdentifier(for: bundle), in: views) == nil]
        }
        XCTAssertEqual(try isOn("com.test.a"), [false, false, false])
        XCTAssertEqual(try isOn("com.test.b"), [false, false, false])
        XCTAssertEqual(try isOn("com.test.c"), [true, true, true])
        XCTAssertEqual(try popup("com.test.a").selectedTag(), MenuBarSection.hidden.rawValue)
        XCTAssertEqual(try popup("com.test.b").selectedTag(), MenuBarSection.alwaysHidden.rawValue)
        let mark = try XCTUnwrap(control(MenuBarAppsSettingsViewController.markIdentifier(for: "com.test.a"), in: Self.subviews(of: pane.view)))
        XCTAssertEqual(mark.accessibilityLabel(), "com.test.a: macOS hides this app")
        XCTAssertFalse(mark.refusesFirstResponder, "the keyboard reaches the mark")

        store.reasons = [:]
        pane.refreshAll()
        XCTAssertEqual(try isOn("com.test.a"), [true, true, true])
        XCTAssertEqual(try popup("com.test.a").selectedTag(), MenuBarSection.visible.rawValue)
        XCTAssertEqual(store.written, 0)
    }

    // Given the row of the macOS extras, with the pause switch off, then on
    // When the Icons list lays out
    // Then only "off" has the mark, the row can be used both times, and the button of the note opens Advanced
    func test_menuBarApps_extrasRowHasTheMarkAndStaysUsable() throws {
        let extras = MenuBarLayoutResolver.systemExtrasBundle
        let saved = Preferences.pauseHidingForUnkeepableItems
        addTeardownBlock { Preferences.pauseHidingForUnkeepableItems = saved }
        AppDefaults.store.set(true, forKey: UserDefaults.Key.pinnedSectionsEnabled)
        AppDefaults.store.set([extras: MenuBarSection.visible.rawValue], forKey: UserDefaultsPinnedSections.key)
        var context = fullContext()
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context) }
        context.menuBarAppsAvailable = true
        for paused in [false, true] {
            Preferences.pauseHidingForUnkeepableItems = paused
            let controller = PreferencesWindowController(context: context)
            windows.append(controller)
            controller.select(.menuBarApps, animate: false)
            let pane = try XCTUnwrap(controller.currentPane as? MenuBarAppsSettingsViewController)
            let views = Self.subviews(of: pane.view)
            let popup = try XCTUnwrap(control(MenuBarAppsSettingsViewController.popupIdentifier(for: extras), in: views) as? NSPopUpButton)
            XCTAssertTrue(popup.isEnabled)
            XCTAssertEqual(popup.selectedTag(), MenuBarSection.visible.rawValue)
            XCTAssertEqual(control(MenuBarAppsSettingsViewController.lockIdentifier(for: extras), in: views)?.isEnabled, true)
            let mark = control(MenuBarAppsSettingsViewController.markIdentifier(for: extras), in: views)
            XCTAssertEqual(mark?.accessibilityLabel(), paused ? nil : "macOS extras (Focus, Now Playing...): macOS hides these items")
            guard !paused else { continue }
            let note = HiddenByMacOSNote(reason: .systemExtras) { pane.follow(.systemExtras) }
            let button = try XCTUnwrap(control(HiddenByMacOSNote.showIdentifier.rawValue, in: Self.subviews(of: note.view)) as? NSButton)
            XCTAssertEqual(button.title, "Open Advanced")
            click(button)
            XCTAssertEqual(controller.selectedTab, .advanced)
        }
    }

    // Given Settings open on Icons with a locked row
    // When the user moves the app, opens it again and comes back to the window
    // Then the row has no mark any more, without another tab in between
    func test_menuBarApps_movedAppLosesItsMarkWhenTheWindowIsKeyAgain() throws {
        var context = fullContext()
        let store = FakeAppsStore(bundles: ["com.test.a"], running: ["com.test.a"])
        store.reasons = ["com.test.a": .movable(URL(fileURLWithPath: "/Volumes/Data/Tool.app", isDirectory: true))]
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context, store: store) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        controller.select(.menuBarApps, animate: false)
        func mark() -> NSControl? {
            control(MenuBarAppsSettingsViewController.markIdentifier(for: "com.test.a"), in: Self.subviews(of: controller.currentPane.view))
        }
        XCTAssertNotNil(mark())
        store.reasons = [:]
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: controller.window)
        XCTAssertNil(mark())
    }

    // Given the note of an app macOS hides
    // When clicking Show in Finder
    // Then the note says what its kind says and the app is shown
    func test_menuBarApps_noteShowsTheAppInFinder() throws {
        var shown = 0
        let reason = HiddenByMacOS.movable(URL(fileURLWithPath: "/Volumes/Data/Tool.app"))
        let note = HiddenByMacOSNote(reason: reason) { shown += 1 }
        let views = Self.subviews(of: note.view)
        XCTAssertTrue(views.contains { ($0 as? NSTextField)?.stringValue == reason.note })
        click(try XCTUnwrap(control(HiddenByMacOSNote.showIdentifier.rawValue, in: views)))
        XCTAssertEqual(shown, 1)

        let downloaded = HiddenByMacOS.movable(URL(fileURLWithPath: "/private/var/folders/ab/T/AppTranslocation/1/d/Tool.app"))
        let plain = Self.subviews(of: HiddenByMacOSNote(reason: downloaded) {}.view)
        XCTAssertNil(control(HiddenByMacOSNote.showIdentifier.rawValue, in: plain))
        XCTAssertTrue(plain.contains { ($0 as? NSTextField)?.stringValue == downloaded.note })
    }

    // Given each tab
    // When selecting it
    // Then the tab control and the (hidden) window title follow, and General stays within the window cap
    // (720 pt) by scrolling: the fullest window, macOS 27 on the direct build, is taller than that
    func test_selectingATab_titlesTheWindow() throws {
        let controller = PreferencesWindowController(context: fullContext())
        for tab in controller.tabs {
            controller.select(tab, animate: false)
            XCTAssertEqual(controller.window?.title, tab.titleKey.localized)
            XCTAssertTrue(controller.currentPane === controller.pane(tab))
            XCTAssertNotNil(controller.pane(tab).view.window, "\(tab) pane is not in the window")
            XCTAssertEqual(controller.tabControl.selectedSegment, controller.tabs.firstIndex(of: tab))
        }
        controller.select(.general, animate: false)
        let height = try XCTUnwrap(controller.window?.frame.height)
        XCTAssertLessThanOrEqual(height, PreferencesWindowController.maxWindowHeight)
        XCTAssertNotNil(controller.paneScroll.documentView, "General is taller than the cap, so it scrolls")
        XCTAssertTrue(controller.currentPane.view.isDescendant(of: controller.paneScroll))
        // A pane that fits is not wrapped in the scroll view.
        controller.select(.about, animate: false)
        XCTAssertNil(controller.paneScroll.documentView)
        XCTAssertNil(controller.paneScroll.superview)
    }

    // MARK: window height

    /// The window on a screen with `screen` points of room, with 60 apps on the Icons tab.
    private func window(screen: CGFloat, chosen: Double? = nil) -> PreferencesWindowController {
        AppDefaults.store.removeObject(forKey: UserDefaults.Key.settingsWindowHeight)
        if let chosen { Preferences.settingsWindowHeight = chosen }
        var context = fullContext()
        let bundles = (0..<60).map { "com.test.app\($0)" }
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context, store: FakeAppsStore(bundles: bundles, running: Set(bundles))) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        controller.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: screen) }
        controller.fitToScreen()
        return controller
    }

    private func height(_ controller: PreferencesWindowController, on tab: SettingsTab) throws -> CGFloat {
        controller.select(tab, animate: false)
        return try XCTUnwrap(controller.window).frame.height
    }

    /// What AppKit does around a drag of the window's bottom edge.
    private func drag(_ controller: PreferencesWindowController, to height: CGFloat) throws {
        let window = try XCTUnwrap(controller.window)
        let note = Notification(name: NSWindow.didResizeNotification, object: window)
        controller.windowWillStartLiveResize(note)
        window.setFrame(NSRect(x: window.frame.minX, y: window.frame.maxY - height, width: window.frame.width, height: height), display: false)
        controller.windowDidEndLiveResize(note)
        window.layoutIfNeeded()
    }

    private func listCard(_ controller: PreferencesWindowController) throws -> SettingsScrollCard {
        try XCTUnwrap(Self.subviews(of: controller.currentPane.view).compactMap { $0 as? SettingsScrollCard }.first)
    }

    // Given a window nobody has dragged
    // When opening each tab
    // Then it is as tall as its pane or 720 pt, that is also the smallest it can be dragged to, and only the height can change
    func test_height_untouchedWindowFollowsEachPane() throws {
        let controller = window(screen: 1200)
        let window = try XCTUnwrap(controller.window)
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertFalse(try XCTUnwrap(window.standardWindowButton(.zoomButton)).isEnabled)
        for tab in controller.tabs {
            let height = try height(controller, on: tab)
            let pane = controller.currentPane.view.fittingSize.height + PreferencesWindowController.tabBarHeight
            XCTAssertEqual(height, min(pane, 720), accuracy: 1, "\(tab)")
            XCTAssertEqual(window.contentMinSize.height, height, accuracy: 0.5, "\(tab)")
            XCTAssertEqual(window.contentMinSize.width, window.contentMaxSize.width)
        }
        _ = try height(controller, on: .menuBarApps)
        XCTAssertEqual(try listCard(controller).height, MenuBarAppsSettingsViewController.maxListHeight)
        XCTAssertNil(AppDefaults.store.object(forKey: UserDefaults.Key.settingsWindowHeight), "opening tabs stores nothing")
    }

    // Given a window dragged taller on one tab
    // When opening the other tabs, and a new window as after a restart
    // Then each has that height, with its pane at the top
    func test_height_draggedHeightStaysAcrossTabsAndRestarts() throws {
        let controller = window(screen: 1200)
        try drag(controller, to: 1000)
        let restarted = PreferencesWindowController(context: controller.context)
        windows.append(restarted)
        restarted.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: 1200) }
        restarted.fitToScreen()
        for each in [controller, restarted] {
            for tab in each.tabs {
                XCTAssertEqual(try height(each, on: tab), 1000, "\(tab)")
                let root = try XCTUnwrap(each.window?.contentView), pane = each.currentPane.view
                XCTAssertEqual(root.bounds.height - pane.convert(pane.bounds, to: root).maxY, PreferencesWindowController.tabBarHeight, accuracy: 0.5,
                               "\(tab): the pane is not at the top")
            }
        }
    }

    // Given a height chosen on a short tab
    // When opening a tab that needs more, then the short one again
    // Then the taller tab still shows as much as it always did, and the short one has the chosen height
    func test_height_neverSmallerThanAnUntouchedWindow() throws {
        let controller = window(screen: 1200)
        let about = try height(controller, on: .about)
        try drag(controller, to: about + 20)
        XCTAssertEqual(try height(controller, on: .general), 720)
        XCTAssertEqual(try height(controller, on: .about), about + 20)
    }

    // Given a chosen height of 1000
    // When the window lands on a screen with 600 pt of room, then on a large one again
    // Then it fits the small screen, can not be dragged past it, and has its 1000 back on the large one
    func test_height_fitsTheScreenAndComesBack() throws {
        let controller = window(screen: 1200, chosen: 1000)
        let window = try XCTUnwrap(controller.window)
        for tab in controller.tabs {
            controller.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: 600) }
            controller.select(tab, animate: false)
            XCTAssertEqual(window.frame.height, 600, "\(tab)")
            XCTAssertEqual(window.contentMaxSize.height, 600, "\(tab)")
            controller.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: 1200) }
            controller.fitToScreen()
            XCTAssertEqual(window.frame.height, 1000, "\(tab)")
        }
        XCTAssertEqual(Preferences.settingsWindowHeight, 1000)
    }

    // Given a chosen height of 1000 and a small screen below a large one
    // When the window is dragged across until most of it is on the small screen, and let go
    // Then it keeps its height during the drag, and is resized once after it, to lie on the small screen
    func test_height_changesOnceAfterADragToAnotherScreen() throws {
        let controller = window(screen: 1200, chosen: 1000)
        let window = try XCTUnwrap(controller.window)
        let large = NSRect(x: 0, y: 800, width: 2000, height: 1200), small = NSRect(x: 0, y: 0, width: 2000, height: 800)
        var isMouseDown = true
        controller.isMouseDown = { isMouseDown }
        controller.visibleFrame = { $0.frame.intersection(large).height > $0.frame.intersection(small).height ? large : small }
        window.setFrameOrigin(NSPoint(x: 100, y: 290)) // 510 pt on the small screen, 490 on the large one
        var heights: [CGFloat] = []
        let resized = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: nil) { _ in
            heights.append(window.frame.height)
            // As when AppKit reports the other screen from inside the resize.
            controller.windowDidChangeScreen(Notification(name: NSWindow.didChangeScreenNotification))
        }
        defer { NotificationCenter.default.removeObserver(resized) }
        controller.windowDidChangeScreen(Notification(name: NSWindow.didChangeScreenNotification))
        XCTAssertEqual(heights, [], "resized during the drag")
        isMouseDown = false
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        XCTAssertEqual(heights, [800])
        XCTAssertEqual(window.frame.minY, 0)
        XCTAssertEqual(Preferences.settingsWindowHeight, 1000)
    }

    // Given 60 apps on the Icons tab
    // When the window is dragged taller
    // Then the list takes all of the new height, the pane still ends with the window, and a click that moves nothing stores nothing
    func test_height_iconsListTakesTheNewHeight() throws {
        let controller = window(screen: 1400)
        let before = try height(controller, on: .menuBarApps)
        try drag(controller, to: before)
        XCTAssertNil(AppDefaults.store.object(forKey: UserDefaults.Key.settingsWindowHeight))
        try drag(controller, to: before + 300)
        XCTAssertEqual(try listCard(controller).height, MenuBarAppsSettingsViewController.maxListHeight + 300, accuracy: 1.5)
        XCTAssertEqual(controller.currentPane.view.frame.height, before + 300 - PreferencesWindowController.tabBarHeight, accuracy: 1.5)
        try drag(controller, to: before)
        XCTAssertEqual(try listCard(controller).height, MenuBarAppsSettingsViewController.maxListHeight, accuracy: 1.5)
    }

    // Given 12 apps, a little more than the list shows
    // When the window is dragged much taller
    // Then the list ends with its last row
    func test_height_iconsListEndsWithItsLastRow() throws {
        let controller = window(screen: 1400)
        let bundles = (0..<12).map { "com.test.app\($0)" }
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: controller.context, store: FakeAppsStore(bundles: bundles, running: Set(bundles))) }
        let few = PreferencesWindowController(context: controller.context)
        windows.append(few)
        few.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: 1400) }
        few.select(.menuBarApps, animate: false)
        try drag(few, to: 1300)
        let card = try listCard(few)
        let rows = try XCTUnwrap(card.scroll.documentView)
        XCTAssertGreaterThan(card.height, MenuBarAppsSettingsViewController.maxListHeight)
        XCTAssertEqual(card.scroll.contentView.bounds.height, rows.frame.height, accuracy: 1.5)
    }

    // MARK: status card

    // Given each status
    // When General shows it
    // Then the card's title and single button match the state
    func test_statusCard_showsEachState() throws {
        let expected: [(SettingsStatus, String, String?)] = [
            (.working, "Hidden Bar is working", nil),
            (.needsAccessibility, "Hidden Bar needs Accessibility access", "Open System Settings"),
            (.nothingHidden, "Hidden Bar is ready. Nothing is hidden yet", nil),
            (.outsideApplications, "Move Hidden Bar to Applications", "Move to Applications"),
            (.appStoreOnMacOS27, "This App Store version can't hide icons on macOS 27", "Learn More…"),
        ]
        for (status, title, button) in expected {
            var context = fullContext(status)
            context.permission = .accessibility
            let general = try XCTUnwrap(PreferencesWindowController(context: context).pane(.general) as? PreferencesViewController)
            _ = general.view
            XCTAssertEqual(general.statusCard.status, status)
            XCTAssertEqual(general.statusCard.title, title.localized)
            XCTAssertEqual(general.statusCard.buttonTitle, button?.localized)
        }
    }

    // Given a macOS before and after Apple renamed the permission
    // When General shows the missing permission
    // Then the card and the row use the name of that macOS
    func test_permission_cardAndRowUseTheNameOfThisMacOS() throws {
        for (permission, other) in [(PermissionWording.protectionOverride, PermissionWording.accessibility), (.accessibility, .protectionOverride)] {
            var context = fullContext(.needsAccessibility)
            context.permission = permission
            let general = try XCTUnwrap(PreferencesWindowController(context: context).pane(.general) as? PreferencesViewController)
            let texts = Self.subviews(of: general.view).compactMap { ($0 as? NSTextField)?.stringValue }
            XCTAssertEqual(general.statusCard.title, permission.request)
            XCTAssertEqual(general.statusCard.caption, permission.explanation)
            XCTAssertTrue(texts.contains(permission.name))
            XCTAssertFalse(texts.contains(other.name))
        }
    }

    // Given nothing hidden, and an Icons list that is empty, filled, switched off, or not there
    // When the card shows
    // Then it offers the list only where there is something to choose, else it names the drag of that engine
    func test_nothingHidden_offersIconsOnlyWhenItHasApps() throws {
        MenuBarAppsPane.makeViewController = { NSViewController() }
        let pinned = UserDefaultsPinnedSections()
        func card(_ os: Int = 27, build: SettingsBuild = .direct) throws -> (PreferencesWindowController, StatusCardView) {
            var context = fullContext(.nothingHidden)
            context.osMajorVersion = os
            context.build = build
            let controller = PreferencesWindowController(context: context)
            windows.append(controller)
            return (controller, try XCTUnwrap(controller.currentPane as? PreferencesViewController).statusCard)
        }
        Preferences.pinnedSectionsEnabled = true
        pinned.sections = [:]
        XCTAssertNil(try card().1.buttonTitle, "the list is empty until the bar has collapsed once")
        XCTAssertEqual(try card().1.caption, PreviewBoundary.arrow.dragHint)

        pinned.sections = [MenuBarLayoutResolver.systemExtrasBundle: .hidden]
        XCTAssertNil(try card().1.buttonTitle, "the row for the macOS items is no app to choose")
        pinned.sections = [MenuBarLayoutResolver.systemExtrasBundle: .hidden, "com.test.a": .visible]
        XCTAssertEqual(try card().1.buttonTitle, "Choose Icons…".localized, "one app beside that row is enough")

        pinned.sections = ["com.test.a": .visible]
        let (controller, filled) = try card()
        XCTAssertEqual(filled.buttonTitle, "Choose Icons…".localized)
        for (os, build) in [(26, SettingsBuild.direct), (26, .appStore)] {
            XCTAssertNil(try card(os, build: build).1.buttonTitle)
            XCTAssertEqual(try card(os, build: build).1.caption, PreviewBoundary.separator.dragHint)
        }
        filled.onAction?(.nothingHidden)
        XCTAssertEqual(controller.selectedTab, .menuBarApps)

        Preferences.pinnedSectionsEnabled = false
        XCTAssertNil(try card().1.buttonTitle, "Icons shows no list with pinned sections off")
    }

    // Given Settings open while no app is hidden
    // When the first app is hidden, and shown again
    // Then the card changes at once
    func test_nothingHidden_cardFollowsTheFirstHiddenApp() throws {
        Preferences.pinnedSectionsEnabled = true
        let pinned = UserDefaultsPinnedSections()
        pinned.sections = ["com.test.a": .visible]
        var context = fullContext(nil)
        context.accessibilityIsMissing = { false }
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let card = try XCTUnwrap(controller.currentPane as? PreferencesViewController).statusCard
        XCTAssertEqual(card.status, .nothingHidden)
        PinnedSectionEdits.set(.hidden, for: "com.test.a", in: pinned)
        XCTAssertEqual(card.status, .working)
        PinnedSectionEdits.set(.visible, for: "com.test.a", in: pinned)
        XCTAssertEqual(card.status, .nothingHidden)
    }

    #if HIDDENBAR_NATIVE_VISIBILITY
    // Given Settings open with pinned sections off, an old table from when they were on, and no app hidden
    // When a read finds the app on the hidden side, then on the visible side again
    // Then the card changes at once
    func test_nothingHidden_cardFollowsTheReadsWithoutPinnedSections() throws {
        let suite = "SettingsWindowTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        Preferences.pinnedSectionsEnabled = false
        UserDefaultsPinnedSections().sections = ["com.test.a": .visible]
        let memory = UserDefaultsSectionMemory(), catalog = MenuBarItemCatalog(defaults: defaults)
        func read(_ section: MenuBarSection) {
            memory.sections = ["com.test.a": section]
            catalog.record(layout: MenuBarLayout(sections: memory.sections), inventory: [])
        }
        read(.visible)
        var context = fullContext(nil)
        context.accessibilityIsMissing = { false }
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let card = try XCTUnwrap(controller.currentPane as? PreferencesViewController).statusCard
        XCTAssertEqual(card.status, .nothingHidden)
        read(.hidden)
        XCTAssertEqual(card.status, .working)
        read(.visible)
        XCTAssertEqual(card.status, .nothingHidden)
    }
    #endif

    // Given General on screen with the separator engine, where macOS tells the app nothing about other icons
    // When an icon comes to the hidden side
    // Then the card changes by itself within a few seconds
    func test_nothingHidden_separatorEngineLooksAgain() throws {
        let before = HiddenSide.isEmpty
        var isEmpty = true
        HiddenSide.isEmpty = { isEmpty }
        var context = fullContext(nil)
        context.osMajorVersion = 26
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        controller.window?.orderFront(nil)
        defer {
            HiddenSide.isEmpty = before
            controller.window?.orderOut(nil)
        }
        let card = try XCTUnwrap(controller.currentPane as? PreferencesViewController).statusCard
        XCTAssertEqual(card.status, .nothingHidden)
        isEmpty = false
        let end = Date().addingTimeInterval(6)
        while card.status != .working, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        XCTAssertEqual(card.status, .working)
    }

    // Given Settings built but closed, with the separator engine
    // When another window comes back from the Dock, or the app is shown again
    // Then no timer starts
    func test_nothingHidden_aClosedWindowStartsNoTimer() throws {
        var context = fullContext(nil)
        context.osMajorVersion = 26
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let general = try XCTUnwrap(controller.currentPane as? PreferencesViewController)
        XCTAssertNotNil(general.view)
        XCTAssertEqual(controller.window?.isVisible, false)
        for name in [NSWindow.didDeminiaturizeNotification, NSApplication.didUnhideNotification] {
            NotificationCenter.default.post(name: name, object: nil)
            XCTAssertNil(general.statusTimer, name.rawValue)
        }
    }

    // Given General with the separator engine, sent to the Dock until the look every 2 seconds has stopped
    // When the window comes back, and then an icon comes to the hidden side
    // Then the card still changes by itself
    func test_nothingHidden_looksAgainAfterTheDock() throws {
        let before = HiddenSide.isEmpty
        var isEmpty = true
        var looks = 0
        HiddenSide.isEmpty = { looks += 1; return isEmpty }
        var context = fullContext(nil)
        context.osMajorVersion = 26
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        let window = try XCTUnwrap(controller.window)
        window.orderFront(nil)
        defer {
            HiddenSide.isEmpty = before
            window.orderOut(nil)
        }
        func wait(_ seconds: TimeInterval, until done: () -> Bool) {
            let end = Date().addingTimeInterval(seconds)
            while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        }
        let general = try XCTUnwrap(controller.currentPane as? PreferencesViewController), card = general.statusCard
        window.miniaturize(nil)
        wait(5) { window.isMiniaturized && !window.isVisible }
        XCTAssertTrue(window.isMiniaturized)
        // Longer than one interval: the timer sees the window gone and ends.
        wait(3) { false }
        let inTheDock = looks
        wait(3) { false }
        XCTAssertEqual(looks, inTheDock, "no look while the window is in the Dock")
        XCTAssertNil(general.statusTimer)

        // Another window comes back, or the app is shown again, while this one stays in the Dock.
        let names = [NSWindow.didDeminiaturizeNotification, NSApplication.didUnhideNotification]
        for name in names {
            NotificationCenter.default.post(name: name, object: nil)
            XCTAssertNil(general.statusTimer, "\(name.rawValue): still in the Dock")
        }

        window.deminiaturize(nil)
        wait(5) { window.isVisible && !window.isMiniaturized }
        wait(1) { false }
        XCTAssertNotNil(general.statusTimer, "back from the Dock")
        // AppKit may let the view appear anew, which starts the looks too. The notifications alone must do it.
        for name in names {
            general.statusTimer?.invalidate()
            general.statusTimer = nil
            NotificationCenter.default.post(name: name, object: window)
            XCTAssertNotNil(general.statusTimer, name.rawValue)
        }
        XCTAssertEqual(card.status, .nothingHidden)
        isEmpty = false
        wait(6) { card.status == .working }
        XCTAssertEqual(card.status, .working)
    }

    // Given Settings open on General, scrolled to its end, in the build with the fewest rows
    // When the note about the arrow comes, and goes
    // Then all of the pane can be reached each time, and what the user looks at does not jump
    func test_arrowNote_growsThePaneInsideItsScrollView() throws {
        AppDefaults.store.removeObject(forKey: UserDefaults.Key.settingsWindowHeight)
        var context = fullContext(nil)
        context.build = .appStore
        context.osMajorVersion = 26
        context.hasNotch = false
        let controller = PreferencesWindowController(context: context)
        controller.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: 1200) }
        controller.select(.general, animate: false)
        let window = try XCTUnwrap(controller.window), clip = controller.paneScroll.contentView
        window.orderFront(nil)
        var placement = ArrowPlacement.missing
        let watch = ArrowPlacementWatch.shared
        watch.start(arrowWindow: nil) { placement }
        defer {
            placement = .placed
            watch.check()
            window.orderOut(nil)
        }
        func paneHeight(_ status: SettingsStatus) throws -> CGFloat {
            window.layoutIfNeeded()
            XCTAssertEqual((controller.currentPane as? PreferencesViewController)?.statusCard.status, status)
            let content = try XCTUnwrap(controller.paneScroll.documentView, "a General that fits the window needs a new window height here")
            XCTAssertEqual(content.frame.height, controller.currentPane.view.fittingSize.height, accuracy: 1, "\(status)")
            return content.frame.height
        }
        let before = try paneHeight(.working)
        let end = before - clip.bounds.height
        XCTAssertGreaterThan(end, 0)
        clip.scroll(to: NSPoint(x: 0, y: end))
        for _ in 0..<ArrowPlacementWatch.looksUntilMissing { watch.look() }
        XCTAssertGreaterThan(try paneHeight(.arrowMissing), before + 20)
        XCTAssertEqual(clip.bounds.minY, end, accuracy: 1, "the note must not scroll the pane")
        placement = .placed
        watch.check()
        XCTAssertEqual(try paneHeight(.working), before, accuracy: 1)
        XCTAssertEqual(clip.bounds.minY, end, accuracy: 1)
    }

    private func setArrowMissing(_ missing: Bool) {
        ArrowPlacementWatch.shared.start(arrowWindow: nil) { missing ? .missing : .placed }
        if missing { (0..<ArrowPlacementWatch.looksUntilMissing).forEach { _ in ArrowPlacementWatch.shared.look() } }
    }

    // Given the window dragged so tall that General fits without scrolling, by 10 pt or by 200 pt
    // When the note about the arrow comes, the user goes to the end of the pane, and the note goes
    // Then the window keeps its height, every row can be reached, and the pane is back at the top with no gap
    func test_arrowNote_cutsNothingInAWindowDraggedTall() throws {
        defer { setArrowMissing(false) }
        for spare in [CGFloat(10), 200] {
            var context = fullContext(nil)
            context.osMajorVersion = 26
            AppDefaults.store.removeObject(forKey: UserDefaults.Key.settingsWindowHeight)
            let controller = PreferencesWindowController(context: context)
            windows.append(controller)
            controller.visibleFrame = { _ in NSRect(x: 0, y: 0, width: 2000, height: 3000) }
            controller.select(.general, animate: false)
            let window = try XCTUnwrap(controller.window), root = try XCTUnwrap(window.contentView)
            let general = try XCTUnwrap(controller.currentPane as? PreferencesViewController)
            let clip = controller.paneScroll.contentView
            let tall = PreferencesWindowController.tabBarHeight + general.view.fittingSize.height + spare
            // Never on screen: there the size of the test Mac's own display would count.
            try drag(controller, to: tall)

            func check(_ status: SettingsStatus, _ step: String) throws {
                window.layoutIfNeeded()
                let name = "\(step), \(spare) pt to spare"
                XCTAssertEqual(general.statusCard.status, status, name)
                XCTAssertEqual(window.frame.height, tall, accuracy: 0.5, name)
                XCTAssertEqual(general.view.frame.height, general.view.fittingSize.height, accuracy: 1, "\(name): the pane is squeezed or stretched")
                // The clip view ends at the window's edge and the pane can be scrolled through it to its last point.
                XCTAssertEqual(clip.convert(clip.bounds, to: root).minY, 0, accuracy: 0.5, name)
                let content = try XCTUnwrap(controller.paneScroll.documentView)
                XCTAssertEqual(content.frame.height, general.view.frame.height, accuracy: 1, name)
                clip.scroll(to: clip.constrainBoundsRect(NSRect(x: 0, y: 10_000, width: clip.bounds.width, height: clip.bounds.height)).origin)
                XCTAssertGreaterThanOrEqual(clip.bounds.maxY, content.frame.maxY - 0.5, "\(name): the end can not be reached")
            }
            func assertAtTop(_ step: String) {
                let gap = root.bounds.height - general.view.convert(general.view.bounds, to: root).maxY
                XCTAssertEqual(gap, PreferencesWindowController.tabBarHeight, accuracy: 0.5, "\(step), \(spare) pt to spare: the pane is not at the top")
            }
            try check(.working, "before")
            assertAtTop("before")
            let before = general.view.frame.height
            setArrowMissing(true)
            try check(.arrowMissing, "note")
            let grown = general.view.frame.height - before
            XCTAssertGreaterThan(grown, 20)
            XCTAssertEqual(clip.bounds.minY, max(0, grown - spare), accuracy: 1, "the note asks for scrolling only where the room ends")
            setArrowMissing(false)
            window.layoutIfNeeded()
            assertAtTop("after")
            try check(.working, "after")
            assertAtTop("after, at the end")
        }
    }

    // Given a Mac that always shows scroll bars, and the note in the direct build with its two buttons
    // When the card carries the texts of each language the app ships
    // Then both buttons have the width they need, side by side inside the card, and no text is cut
    func test_arrowNote_buttonsFitInEveryLanguage() throws {
        let controller = PreferencesWindowController(context: fullContext(.arrowMissing))
        windows.append(controller)
        controller.select(.general, animate: false)
        let window = try XCTUnwrap(controller.window)
        forceAlwaysVisibleScrollers(in: try XCTUnwrap(window.contentView))
        let card = try XCTUnwrap(controller.currentPane as? PreferencesViewController).statusCard
        let keys = ["Open Menu Bar Settings", "Open Hidden Bar Again"]
        let buttons = try keys.map { key in
            try XCTUnwrap(Self.subviews(of: card).compactMap { $0 as? NSButton }.first { $0.title == key.localized })
        }
        let labels = Self.subviews(of: card).compactMap { $0 as? NSTextField }
        let labelKeys = try labels.map { label in
            try XCTUnwrap(["The Hidden Bar arrow is not in your menu bar",
                           "In System Settings > Menu Bar, turn on Hidden Bar, then open it again. If it is already on, quit other apps that hide menu bar icons."]
                .first { $0.localized == label.stringValue })
        }
        XCTAssertEqual(labels.count, 2)
        let languages = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThanOrEqual(languages.count, 16)
        for language in languages {
            let path = try XCTUnwrap(Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language))
            let table = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
            for (button, key) in zip(buttons, keys) { button.title = try XCTUnwrap(table[key], "\(language): \(key)") }
            for (label, key) in zip(labels, labelKeys) { label.stringValue = try XCTUnwrap(table[key], "\(language): \(key)") }
            window.layoutIfNeeded()
            window.layoutIfNeeded()
            XCTAssertLessThan(card.frame.width, SettingsMetrics.contentWidth, "negative control: the scroll bar takes room")
            let frames = buttons.map { $0.convert($0.bounds, to: card) }
            for (button, frame) in zip(buttons, frames) {
                XCTAssertGreaterThanOrEqual(frame.width, button.intrinsicContentSize.width - 0.5, "\(language): \(button.title) is cut")
                XCTAssertGreaterThanOrEqual(frame.minX, 14, language)
                XCTAssertLessThanOrEqual(frame.maxX, card.bounds.width - 14, "\(language): \(button.title) leaves the card")
            }
            XCTAssertFalse(frames[0].intersects(frames[1]), "\(language): the buttons overlap")
            for label in labels {
                let needed = try XCTUnwrap(label.cell).cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: .greatestFiniteMagnitude)).height
                XCTAssertLessThanOrEqual(needed, label.frame.height + 0.5, "\(language): \(label.stringValue) is cut")
                XCTAssertLessThanOrEqual(label.convert(label.bounds, to: card).maxX, card.bounds.width - 13.5, language)
            }
        }
    }

    // Given General and Advanced
    // When looking for "Show this window when Hidden Bar opens"
    // Then it stands in General, right under "Open Hidden Bar at login"
    func test_showWindowSwitch_standsUnderOpenAtLogin() throws {
        let controller = PreferencesWindowController(context: fullContext())
        windows.append(controller)
        let general = Self.subviews(of: controller.pane(.general).view).compactMap { ($0 as? PrefSwitch)?.identifier?.rawValue }
        XCTAssertEqual(general.prefix(2), [UserDefaults.Key.isAutoStart, UserDefaults.Key.isShowPreference])
        XCTAssertNil(control(UserDefaults.Key.isShowPreference, in: Self.subviews(of: controller.pane(.advanced).view)))
    }

    // Given the event macOS opens the app with
    // When it carries the mark of a login item, another mark, or none, or there is no event
    // Then only the login item keeps Settings closed, whatever the switch says
    func test_launch_opensNoWindowAtLogin() {
        func open(_ mark: Int?, id: Int = Int(kAEOpenApplication)) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(id), targetDescriptor: nil,
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            if let mark { event.setParam(NSAppleEventDescriptor(enumCode: OSType(mark)), forKeyword: AEKeyword(keyAEPropData)) }
            return event
        }
        XCTAssertTrue(AppDelegate.isLoginItemLaunch(open(Int(keyAELaunchedAsLogInItem))))
        XCTAssertFalse(AppDelegate.isLoginItemLaunch(open(Int(keyAELaunchedAsServiceItem))))
        XCTAssertFalse(AppDelegate.isLoginItemLaunch(open(nil)))
        XCTAssertFalse(AppDelegate.isLoginItemLaunch(open(Int(keyAELaunchedAsLogInItem), id: Int(kAEReopenApplication))))
        XCTAssertFalse(AppDelegate.isLoginItemLaunch(nil))
        for wanted in [true, false] {
            XCTAssertFalse(AppDelegate.showsSettings(wanted: wanted, openedAtLogin: true))
            XCTAssertEqual(AppDelegate.showsSettings(wanted: wanted, openedAtLogin: false), wanted)
        }
    }

    // Given "Show this window when Hidden Bar opens" off
    // When the user opens Hidden Bar again
    // Then Settings shows only while its note says the arrow is missing
    func test_reopen_showsSettingsOnlyWhileTheArrowNoteIsUp() {
        Preferences.isShowPreference = false
        for status in [SettingsStatus.arrowMissing, .working, .needsAccessibility, .outsideApplications, .appStoreOnMacOS27, .macOSBlocksHiding] {
            var shown = false
            let leftToAppKit = AppDelegate.handleReopen(status: status) { shown = true }
            XCTAssertEqual(shown, status == .arrowMissing, "\(status)")
            XCTAssertEqual(leftToAppKit, status != .arrowMissing, "\(status)")
        }
    }

    // Given an arrow macOS gives no place
    // When each build shows the note
    // Then only the direct build offers to open Hidden Bar again; the App Store text names ⌘Q, which the app's menu has
    func test_statusCard_arrowNote_reopensOnlyInTheDirectBuild() throws {
        for build in [SettingsBuild.direct, .appStore] {
            var context = fullContext(.arrowMissing)
            context.build = build
            let general = try XCTUnwrap(PreferencesWindowController(context: context).pane(.general) as? PreferencesViewController)
            _ = general.view
            let card = general.statusCard
            XCTAssertEqual(card.title, "The Hidden Bar arrow is not in your menu bar".localized)
            XCTAssertNil(card.buttonTitle)
            XCTAssertEqual(card.buttonTitlesBelow, ["Open Menu Bar Settings".localized] + (build == .direct ? ["Open Hidden Bar Again".localized] : []))
            XCTAssertEqual(card.caption.contains("⌘Q"), build == .appStore)
        }
        let quit = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items).first { $0.keyEquivalent == "q" }
        XCTAssertEqual(quit?.action, #selector(NSApplication.terminate(_:)))
        let working = StatusCardView()
        working.configure(.working, shortcut: nil, runningFolder: nil)
        XCTAssertEqual(working.buttonTitlesBelow, [])
    }

    // Given the new window's strings
    // When looking in every Localizable.strings the app ships
    // Then each locale carries them (English text for now), so none shows a raw key
    func test_everyLocale_carriesTheSettingsKeys() {
        let keys = ["Hidden Bar is working", "Hide icons again", "Never", "After %d seconds", "Your menu bar",
                    "This App Store version can't hide icons on macOS 27", "Check for Updates…", "What's new",
                    "Right-click on the arrow", "Show menu", "Show always-hidden icons",
                    "Option-click the arrow to see always-hidden icons.", "Option-right-click the arrow to open the menu.",
                    "Language", "App language", "System (follow macOS)",
                    "Takes effect after Hidden Bar restarts.", "Restart Hidden Bar to apply the new language.",
                    "Restart Now", "Later"]
        let localizations = Bundle.main.localizations.filter { $0 != "Base" }
        XCTAssertGreaterThan(localizations.count, 5)
        for locale in localizations {
            guard let path = Bundle.main.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: locale),
                  let table = NSDictionary(contentsOfFile: path) as? [String: String] else {
                XCTFail("no Localizable.strings for \(locale)")
                continue
            }
            for key in keys {
                XCTAssertNotNil(table[key], "\(locale) is missing \"\(key)\"")
            }
        }
    }

    // Given the version, the build and where the app came from
    // When About makes the "Report a problem" link
    // Then it opens the form for users with those three in its fields, readable again after encoding
    func test_about_reportLinkFillsInTheVersions() throws {
        let direct = AboutViewController.reportURL(macOS: "Version 27.3 (Build 26D50)", version: "1.15.0", build: "28", kind: .direct)
        let parts = try XCTUnwrap(URLComponents(url: direct, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.path, "/consolelabs/hidden/issues/new")
        XCTAssertEqual(parts.queryItems, [
            URLQueryItem(name: "template", value: "problem.yml"), URLQueryItem(name: "macos", value: "Version 27.3 (Build 26D50)"),
            URLQueryItem(name: "hidden-bar", value: "1.15.0 (28)"), URLQueryItem(name: "source", value: "Direct download"),
        ])
        let store = AboutViewController.reportURL(macOS: "x", version: nil, build: nil, kind: .appStore)
        XCTAssertTrue(store.absoluteString.hasSuffix("hidden-bar=?&source=Mac%20App%20Store"), store.absoluteString)
    }

    // Given About in the direct build on macOS 27, then on macOS 26
    // When looking for the link to the page of limits
    // Then only macOS 27 has it
    func test_about_limitsLinkIsForMacOS27() {
        func links(_ os: Int) -> [URL] {
            var context = fullContext()
            context.osMajorVersion = os
            return allViews(PreferencesWindowController(context: context)).compactMap { ($0 as? LinkButton)?.url }
        }
        XCTAssertTrue(links(27).contains(AboutViewController.limitsURL))
        XCTAssertFalse(links(26).contains(AboutViewController.limitsURL))
    }

    // Given the menu of the arrow
    // When auto-hide is on, then off
    // Then Settings… has Command-Comma, and one item with a check mark stands for auto-hide
    func test_arrowMenu_namesSettingsAndChecksAutoHide() throws {
        let bar = try XCTUnwrap((NSApp.delegate as? AppDelegate)?.statusBarController, "the test host owns the status bar controller")
        for isOn in [true, false] {
            Preferences.isAutoHide = isOn
            let items = bar.getContextMenu().items
            let settings = try XCTUnwrap(items.first { $0.title == "Settings…" })
            XCTAssertEqual(settings.keyEquivalent, ",")
            XCTAssertEqual(settings.keyEquivalentModifierMask, .command)
            XCTAssertEqual(items.first { $0.title == "Hide Icons Again Automatically" }?.state, isOn ? .on : .off)
        }
    }

    // MARK: card layout

    /// The cards of a pane: the wide arranged subviews of its form, looking into nested stacks, never text.
    private func cards(of pane: SettingsPaneController) -> [NSView] {
        func walk(_ stack: NSStackView) -> [NSView] {
            stack.arrangedSubviews.flatMap { view -> [NSView] in
                if view.isHidden || view is NSTextField { return [] }
                if let inner = view as? NSStackView { return walk(inner) }
                return view.frame.width > 300 ? [view] : []
            }
        }
        return walk(pane.form)
    }

    /// What a mouse user has: every scroll view keeps its scroller on screen and takes room for it.
    private func forceAlwaysVisibleScrollers(in root: NSView) {
        for scroll in ([root] + Self.subviews(of: root)).compactMap({ $0 as? NSScrollView }) {
            scroll.scrollerStyle = .legacy
            scroll.autohidesScrollers = false
            scroll.hasVerticalScroller = true
            scroll.tile()
        }
    }

    /// Captions that wrap to several lines at the window's width, as in German.
    private final class WrappedCaptionsPane: SettingsPaneController {
        override func buildForm() {
            let rows = (0..<6).map { index in
                SettingsForm.row("Row \(index)", caption: String(repeating: "A long caption that wraps onto several lines. ", count: 10),
                                 control: NSButton(title: "Go", target: nil, action: nil))
            }
            addSection(nil, rows: rows)
        }
    }

    // Given panes whose captions wrap (the real ones, and one built to wrap to several lines per row)
    // When the window opens each tab at its own size
    // Then a pane that does not scroll is as tall as its laid-out content, so no row is cut off below the window
    func test_everyTab_fitsItsContentOrScrolls() throws {
        var context = fullContext()
        context.menuBarAppsAvailable = true
        MenuBarAppsPane.makeViewController = { WrappedCaptionsPane(context: context) }
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        var checked = 0
        for tab in controller.tabs {
            controller.select(tab, animate: false)
            let window = try XCTUnwrap(controller.window)
            window.layoutIfNeeded()
            window.layoutIfNeeded()
            guard let pane = controller.currentPane as? SettingsPaneController else { continue }
            if pane.view.isDescendant(of: controller.paneScroll) { checked += 1; continue }
            let visible = try XCTUnwrap(window.contentView).bounds.height - PreferencesWindowController.tabBarHeight
            let needed = pane.form.fittingSize.height
            XCTAssertGreaterThanOrEqual(visible + 0.5, needed,
                                        "\(tab): the window shows \(visible) pt of pane but the content needs \(needed) pt, so the last rows are cut off")
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 4)
    }

    // Given a Mac set to always show scroll bars, and an Icons list long enough to scroll
    // When each Settings tab lays out
    // Then every card on the tab has the same left and right edge, the left and right insets are
    // equal, and nothing runs past the visible width
    func test_everyTab_cardsShareEdgesWhenScrollersAreAlwaysVisible() throws {
        var context = fullContext()
        let bundles = (0..<30).map { "com.test.app\($0)" }
        let store = FakeAppsStore(bundles: bundles, running: Set(bundles))
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context, store: store) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        var checked = 0
        for tab in controller.tabs {
            controller.select(tab, animate: false)
            let window = try XCTUnwrap(controller.window)
            forceAlwaysVisibleScrollers(in: try XCTUnwrap(window.contentView))
            window.layoutIfNeeded()
            guard let pane = controller.currentPane as? SettingsPaneController else { continue }
            let scrolls = pane.view.isDescendant(of: controller.paneScroll)
            let region: NSView = scrolls ? controller.paneScroll.contentView : pane.view
            let frames = cards(of: pane).map { $0.convert($0.bounds, to: region) }
            XCTAssertGreaterThan(frames.count, 0, "\(tab) has no cards")
            guard let first = frames.first else { continue }
            for frame in frames {
                XCTAssertEqual(frame.minX, first.minX, accuracy: 0.5, "\(tab): a card starts at another x")
                XCTAssertEqual(frame.maxX, first.maxX, accuracy: 0.5, "\(tab): a card ends at another x")
            }
            XCTAssertEqual(first.minX, SettingsMetrics.sideInset, accuracy: 0.5, "\(tab): left inset")
            XCTAssertEqual(region.bounds.width - first.maxX, first.minX, accuracy: 0.5,
                           "\(tab): the right inset is not the left one (visible width \(region.bounds.width), cards end at \(first.maxX))")
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 4, "General, Icons, Appearance and Advanced are all checked")
    }

    // Given a Mac set to always show scroll bars, which narrows every pane
    // When each Settings tab lays out
    // Then no label is clipped: each label ends inside the visible width and is tall enough for its text at the
    // width it actually has
    func test_everyTab_noTextIsClippedWhenScrollersAreAlwaysVisible() throws {
        var context = fullContext()
        let bundles = (0..<30).map { "com.test.app\($0)" }
        let store = FakeAppsStore(bundles: bundles, running: Set(bundles))
        MenuBarAppsPane.makeViewController = { MenuBarAppsSettingsViewController(context: context, store: store) }
        context.menuBarAppsAvailable = true
        let controller = PreferencesWindowController(context: context)
        windows.append(controller)
        var checked = 0
        for tab in controller.tabs {
            controller.select(tab, animate: false)
            let window = try XCTUnwrap(controller.window)
            forceAlwaysVisibleScrollers(in: try XCTUnwrap(window.contentView))
            window.layoutIfNeeded()
            window.layoutIfNeeded()
            guard let pane = controller.currentPane as? SettingsPaneController else { continue }
            let region: NSView = pane.view.isDescendant(of: controller.paneScroll) ? controller.paneScroll.contentView : pane.view
            for field in Self.subviews(of: pane.view).compactMap({ $0 as? NSTextField }) where !field.isHidden && field.frame.width > 1 {
                let text = field.stringValue
                guard !text.isEmpty, let cell = field.cell else { continue }
                XCTAssertLessThanOrEqual(field.convert(field.bounds, to: region).maxX, region.bounds.width + 0.5,
                                         "\(tab): \"\(text.prefix(40))...\" runs past the visible width \(region.bounds.width)")
                let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.frame.width, height: .greatestFiniteMagnitude)).height
                XCTAssertLessThanOrEqual(needed, field.frame.height + 0.5,
                                         "\(tab): \"\(text.prefix(40))...\" needs \(needed) pt at width \(field.frame.width) but has \(field.frame.height)")
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 20)
    }

    // Given an Icons list that scrolls
    // When it lays out with an always-visible scroller
    // Then the list is one card as wide as the others and its scroller sits inside that card
    func test_menuBarApps_listScrollerSitsInsideItsCard() throws {
        let bundles = (0..<30).map { "com.test.app\($0)" }
        let pane = MenuBarAppsSettingsViewController(context: fullContext(), store: FakeAppsStore(bundles: bundles, running: Set(bundles)))
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 900))
        host.addSubview(pane.view)
        pane.view.frame = host.bounds
        forceAlwaysVisibleScrollers(in: pane.view)
        host.layoutSubtreeIfNeeded()
        // Every frame the pane draws: a group that draws its own, or a scrolling card.
        let drawn = Self.subviews(of: pane.view).filter { $0 is SettingsGroupView || $0 is SettingsScrollCard }
        let frames = drawn.map { $0.convert($0.bounds, to: host) }
        XCTAssertEqual(frames.count, 3, "the new-icon card, the list card and the reset card")
        for frame in frames {
            XCTAssertEqual(frame.minX, SettingsMetrics.sideInset, accuracy: 0.5)
            XCTAssertEqual(frame.width, SettingsMetrics.contentWidth, accuracy: 0.5, "every card is as wide as the others")
        }
        let scroll = try XCTUnwrap(Self.subviews(of: pane.view).compactMap { $0 as? NSScrollView }.first)
        let scrollFrame = scroll.convert(scroll.bounds, to: host)
        let list = try XCTUnwrap(frames.first { $0.contains(CGPoint(x: scrollFrame.midX, y: scrollFrame.midY)) })
        XCTAssertGreaterThanOrEqual(scrollFrame.minX, list.minX)
        XCTAssertLessThanOrEqual(scrollFrame.maxX, list.maxX, "the list's scroller is inside the card")
    }

    // Given running apps with and without a caption, and one that is not running
    // When the Icons list lays out
    // Then every row starts its text at the same x, and the row with Remove is no taller than a captioned row
    func test_menuBarApps_rowsAlignWhetherOrNotTheyOfferRemove() throws {
        let store = FakeAppsStore(bundles: ["com.test.a", "com.test.b", "com.test.gone"], running: ["com.test.a", "com.test.b"])
        store.captions = ["com.test.a": "macOS", "com.test.b": "macOS"]
        let pane = MenuBarAppsSettingsViewController(context: fullContext(), store: store)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 900))
        host.addSubview(pane.view)
        pane.view.frame = host.bounds
        host.layoutSubtreeIfNeeded()
        let views = Self.subviews(of: pane.view)
        func row(_ bundle: String) throws -> NSView {
            let popup = try XCTUnwrap(control(MenuBarAppsSettingsViewController.popupIdentifier(for: bundle), in: views))
            return try XCTUnwrap(popup.superview?.superview)
        }
        func textsMinX(_ row: NSView) throws -> CGFloat {
            try XCTUnwrap(row.subviews.first { $0 is NSStackView }).frame.minX
        }
        let captioned = try row("com.test.a"), removable = try row("com.test.gone")
        XCTAssertEqual(try textsMinX(captioned), try textsMinX(removable), accuracy: 0.5)
        XCTAssertEqual(removable.frame.height, captioned.frame.height, accuracy: 0.5,
                       "a row with Remove is as tall as a row with a caption")
    }

    // Given a row's Ignore drags checkbox and the footnote above the list
    // When reading them
    // Then each says in plain words what Ignore drags does
    func test_menuBarApps_ignoreDragsExplainsItself() throws {
        let pane = MenuBarAppsSettingsViewController(context: fullContext(), store: FakeAppsStore(bundles: ["com.test.a"], running: ["com.test.a"]))
        let views = Self.subviews(of: pane.view)
        let lock = try XCTUnwrap(control(MenuBarAppsSettingsViewController.lockIdentifier(for: "com.test.a"), in: views))
        let tip = try XCTUnwrap(lock.toolTip)
        XCTAssertTrue(tip.contains("moves on its own") && tip.contains("SwiftBar"), tip)
        let footnote = try XCTUnwrap(views.compactMap { ($0 as? NSTextField)?.stringValue }.first { $0.hasPrefix("Each app stays in the section") })
        XCTAssertTrue(footnote.contains("Ignore drags keeps an app in its section even when its icon moves on its own (SwiftBar, BitBar)."), footnote)
    }

    // Given the direct build on macOS 27, then the separator engine
    // When General draws the preview
    // Then the arrow is the edge on 27 and the "|" separator otherwise
    func test_preview_matchesTheEngine() throws {
        var context = fullContext()
        let native = try XCTUnwrap(PreferencesWindowController(context: context).pane(.general) as? PreferencesViewController)
        _ = native.view
        XCTAssertEqual(native.preview.boundary, .arrow)

        context.osMajorVersion = 26
        let legacy = try XCTUnwrap(PreferencesWindowController(context: context).pane(.general) as? PreferencesViewController)
        _ = legacy.view
        XCTAssertEqual(legacy.preview.boundary, .separator)
    }
}

private final class ButtonPresses: NSObject {
    private(set) var titles: [String] = []
    @objc func press(_ sender: NSButton) { titles.append(sender.title) }
}

/// A store with fixed apps and a running set the test can change.
private final class FakeAppsStore: MenuBarAppsStore {
    let bundles: [String]
    var running: Set<String>
    private(set) var runningReads = 0
    private(set) var removed: [String] = []

    init(bundles: [String], running: Set<String>) {
        self.bundles = bundles
        self.running = running
    }

    var isEnabled: Bool { true }
    func entries() -> [PinnedSectionsList.Entry] {
        PinnedSectionsList.entries(table: Dictionary(uniqueKeysWithValues: bundles.map { ($0, sections[$0] ?? .visible) }), name: { $0 })
    }
    var captions: [String: String] = [:]
    func identity(for bundle: String) -> MenuBarAppIdentity.Resolved { .init(name: bundle, icon: .generic, caption: captions[bundle]) }
    func icon(for bundle: String) -> NSImage { NSImage() }
    func runningBundles() -> Set<String> { runningReads += 1; return running }
    var sections: [String: MenuBarSection] = [:]
    var reasons: [String: HiddenByMacOS] = [:]
    func hiddenByMacOS() -> [String: HiddenByMacOS] { reasons }
    private(set) var written = 0
    func set(_ section: MenuBarSection, for bundle: String) { written += 1 }
    func setIgnoresDrags(_ ignores: Bool, for bundle: String) {}
    func resetAllToVisible() {}
    func remove(_ bundle: String) { removed.append(bundle) }
    func enable() {}
}
