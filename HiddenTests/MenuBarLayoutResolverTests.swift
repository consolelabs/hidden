import XCTest
@testable import Hidden_Bar

private func makeItem(bundleIdentifier: String?, x: CGFloat, width: CGFloat = 22, height: CGFloat = 22) -> MenuBarInventoryItem {
    MenuBarInventoryItem(
        bundleIdentifier: bundleIdentifier,
        frame: CGRect(x: x, y: 0, width: width, height: height)
    )
}

/// Contract: MenuBarLayoutResolver.resolve buckets each inventoried menu-bar
/// item into the section its frame sits in, keyed by owning bundle. Bundles in
/// systemItemOwners (MenuBarAgent, Control Center) are macOS's own controls,
/// protected by system item identifiers, so they stay out of the layout;
/// SystemUIServer's legacy Menu Extras (Time Machine...) carry no system item
/// identifier and must be sectioned by position like any other app or they can
/// never be allowed visible.
/// Serves: NativeVisibilityEngine, which keeps only the layout's visible
/// bundles on screen — a SystemUIServer extra excluded here would always be
/// hidden by macOS.
/// Behaviors covered (6): a SystemUIServer item right of the arrow resolves
/// visible, left of the arrow resolves hidden, the most visible of several
/// same-bundle items wins, an item left of the always-hidden separator
/// resolves always hidden, the visible side flips in RTL, and a Control
/// Center item is excluded from the layout entirely.
/// These verify resolution over synthetic inputs only; they do not replace
/// on-device verification that real Menu Extras behave as assumed.
/// Mock boundary: none — pure function over an array of value-type structs.
final class MenuBarLayoutResolverTests: XCTestCase {

    // Given a SystemUIServer Menu Extra positioned right of the arrow (LTR)
    // When resolving the layout
    // Then its bundle lands in the visible section
    func test_systemUIServerItemRightOfArrow_resolvesVisible() {
        let item = makeItem(bundleIdentifier: "com.apple.systemuiserver", x: 600)
        let separator = CGRect(x: 490, y: 0, width: 20, height: 22)

        let layout = MenuBarLayoutResolver.resolve(inventory: [item],
                                                   separatorFrame: separator,
                                                   alwaysHiddenSeparatorFrame: nil,
                                                   isLTR: true,
                                                   excludingBundle: "com.dwarvesv.minimalbar")

        XCTAssertEqual(layout.sections["com.apple.systemuiserver"], .visible,
                       "a SystemUIServer Menu Extra right of the arrow must resolve visible")
        XCTAssertEqual(layout.bundles(in: [.visible]), ["com.apple.systemuiserver"])
    }

    // Given a SystemUIServer Menu Extra positioned left of the arrow (LTR)
    // When resolving the layout
    // Then its bundle lands in the hidden section
    func test_systemUIServerItemLeftOfArrow_resolvesHidden() {
        let item = makeItem(bundleIdentifier: "com.apple.systemuiserver", x: 100)
        let separator = CGRect(x: 490, y: 0, width: 20, height: 22)

        let layout = MenuBarLayoutResolver.resolve(inventory: [item],
                                                   separatorFrame: separator,
                                                   alwaysHiddenSeparatorFrame: nil,
                                                   isLTR: true,
                                                   excludingBundle: "com.dwarvesv.minimalbar")

        XCTAssertEqual(layout.sections["com.apple.systemuiserver"], .hidden,
                       "a SystemUIServer Menu Extra left of the arrow must resolve hidden")
        XCTAssertEqual(layout.bundles(in: [.hidden]), ["com.apple.systemuiserver"])
    }

    // Given a Control Center item positioned right of the arrow (LTR)
    // When resolving the layout
    // Then it is excluded from the layout, protected by its system item ID
    func test_controlCenterItem_isExcludedFromLayout() {
        let item = makeItem(bundleIdentifier: "com.apple.controlcenter", x: 600)
        let separator = CGRect(x: 490, y: 0, width: 20, height: 22)

        let layout = MenuBarLayoutResolver.resolve(inventory: [item],
                                                   separatorFrame: separator,
                                                   alwaysHiddenSeparatorFrame: nil,
                                                   isLTR: true,
                                                   excludingBundle: "com.dwarvesv.minimalbar")

        XCTAssertNil(layout.sections["com.apple.controlcenter"],
                     "a Control Center item must stay out of the layout")
        XCTAssertTrue(layout.sections.isEmpty)
    }

    // Given two SystemUIServer Menu Extras, one left and one right of the
    // arrow (LTR)
    // When resolving the layout
    // Then the bundle lands in the most visible section
    func test_systemUIServerItemsStraddlingArrow_resolvesVisible() {
        let hiddenItem = makeItem(bundleIdentifier: "com.apple.systemuiserver", x: 100)
        let visibleItem = makeItem(bundleIdentifier: "com.apple.systemuiserver", x: 600)
        let separator = CGRect(x: 490, y: 0, width: 20, height: 22)

        let layout = MenuBarLayoutResolver.resolve(inventory: [hiddenItem, visibleItem],
                                                   separatorFrame: separator,
                                                   alwaysHiddenSeparatorFrame: nil,
                                                   isLTR: true,
                                                   excludingBundle: "com.dwarvesv.minimalbar")

        XCTAssertEqual(layout.sections["com.apple.systemuiserver"], .visible,
                       "the most visible item must win, or a kept-visible extra could be hidden by a sibling")
        XCTAssertEqual(layout.bundles(in: [.visible]), ["com.apple.systemuiserver"])
    }

    // Given a SystemUIServer Menu Extra left of the always-hidden separator
    // (LTR)
    // When resolving the layout
    // Then its bundle lands in the always-hidden section
    func test_systemUIServerItemLeftOfAlwaysHiddenSeparator_resolvesAlwaysHidden() {
        let item = makeItem(bundleIdentifier: "com.apple.systemuiserver", x: 100)
        let separator = CGRect(x: 490, y: 0, width: 20, height: 22)
        let alwaysHiddenSeparator = CGRect(x: 300, y: 0, width: 20, height: 22)

        let layout = MenuBarLayoutResolver.resolve(inventory: [item],
                                                   separatorFrame: separator,
                                                   alwaysHiddenSeparatorFrame: alwaysHiddenSeparator,
                                                   isLTR: true,
                                                   excludingBundle: "com.dwarvesv.minimalbar")

        XCTAssertEqual(layout.sections["com.apple.systemuiserver"], .alwaysHidden,
                       "a SystemUIServer Menu Extra left of the always-hidden separator must resolve always hidden")
        XCTAssertEqual(layout.bundles(in: [.alwaysHidden]), ["com.apple.systemuiserver"])
    }

    // Given a SystemUIServer Menu Extra positioned left of the arrow (RTL)
    // When resolving the layout
    // Then its bundle lands in the visible section
    func test_systemUIServerItemLeftOfArrow_resolvesVisibleInRTL() {
        let item = makeItem(bundleIdentifier: "com.apple.systemuiserver", x: 100)
        let separator = CGRect(x: 490, y: 0, width: 20, height: 22)

        let layout = MenuBarLayoutResolver.resolve(inventory: [item],
                                                   separatorFrame: separator,
                                                   alwaysHiddenSeparatorFrame: nil,
                                                   isLTR: false,
                                                   excludingBundle: "com.dwarvesv.minimalbar")

        XCTAssertEqual(layout.sections["com.apple.systemuiserver"], .visible,
                       "in RTL the visible side flips, so left of the arrow must resolve visible")
        XCTAssertEqual(layout.bundles(in: [.visible]), ["com.apple.systemuiserver"])
    }
}

/// System item allow-list: which MenuBarClientCore tokens stay visible for a
/// bar state, given per-token section overrides (default visible).
final class SystemItemAllowListTests: XCTestCase {

    func test_defaultsKeepKnownModulesWhenCollapsed() {
        XCTAssertEqual(
            SystemItemAllowList.allowed(overrides: [:], bar: .collapsed),
            MenuBarSystemModule.allCases.map(\.token)
        )
    }

    func test_forceHiddenClockStaysOutOfEveryOrdinaryBarState() {
        let overrides = [MenuBarSystemModule.clock.token: MenuBarSection.forcedHidden]
        for bar: SystemItemAllowList.BarState in [.collapsed, .expanded(showAlwaysHidden: false), .expanded(showAlwaysHidden: true)] {
            XCTAssertFalse(
                SystemItemAllowList.allowed(overrides: overrides, bar: bar).contains(MenuBarSystemModule.clock.token),
                "force-hidden clock must stay out for \(bar)"
            )
        }
    }

    // The always-hidden control's Option-click is the one way back to a
    // force-hidden extra.
    func test_forceHiddenClockReturnsOnlyForTheDeepestReveal() {
        let overrides = [MenuBarSystemModule.clock.token: MenuBarSection.forcedHidden]
        XCTAssertTrue(
            SystemItemAllowList.allowed(overrides: overrides, bar: .everything)
                .contains(MenuBarSystemModule.clock.token))
    }

    func test_forceHiddenControlCenterOmitsBothBentoTokens() {
        let overrides: [Int: MenuBarSection] = [
            MenuBarSystemModule.primaryBentoBox.token: .forcedHidden,
            MenuBarSystemModule.bentoBox.token: .forcedHidden,
        ]
        let allowed = SystemItemAllowList.allowed(overrides: overrides, bar: .collapsed)
        XCTAssertFalse(allowed.contains(MenuBarSystemModule.primaryBentoBox.token))
        XCTAssertFalse(allowed.contains(MenuBarSystemModule.bentoBox.token))
        XCTAssertEqual(allowed.count, MenuBarSystemModule.allCases.count - 2)
        XCTAssertTrue(allowed.contains(MenuBarSystemModule.clock.token))
        XCTAssertTrue(allowed.contains(MenuBarSystemModule.wifi.token))
    }

    func test_hiddenWifiReturnsOnlyWhenExpanded() {
        let overrides = [MenuBarSystemModule.wifi.token: MenuBarSection.hidden]
        XCTAssertFalse(SystemItemAllowList.allowed(overrides: overrides, bar: .collapsed)
            .contains(MenuBarSystemModule.wifi.token))
        XCTAssertTrue(SystemItemAllowList.allowed(overrides: overrides, bar: .expanded(showAlwaysHidden: false))
            .contains(MenuBarSystemModule.wifi.token))
    }

    func test_alwaysHiddenBatteryOnlyWhenAlwaysHiddenShown() {
        let overrides = [MenuBarSystemModule.battery.token: MenuBarSection.alwaysHidden]
        XCTAssertFalse(SystemItemAllowList.allowed(overrides: overrides, bar: .collapsed)
            .contains(MenuBarSystemModule.battery.token))
        XCTAssertFalse(SystemItemAllowList.allowed(overrides: overrides, bar: .expanded(showAlwaysHidden: false))
            .contains(MenuBarSystemModule.battery.token))
        XCTAssertTrue(SystemItemAllowList.allowed(overrides: overrides, bar: .expanded(showAlwaysHidden: true))
            .contains(MenuBarSystemModule.battery.token))
    }
}

/// FancyTool-style section groups → app allow-list (forcedHidden joins only for
/// the deepest reveal).
final class MenuBarSectionGroupsTests: XCTestCase {

    private let sections: [String: MenuBarSection] = [
        "com.visible": .visible,
        "com.hidden": .hidden,
        "com.always": .alwaysHidden,
        "com.forced": .forcedHidden,
    ]

    func test_collapsedKeepsOnlyVisible() {
        XCTAssertEqual(
            MenuBarSectionGroups.allowedBundles(sections: sections, bar: .collapsed),
            ["com.visible"])
    }

    func test_expandedWithoutAlwaysHidden() {
        XCTAssertEqual(
            MenuBarSectionGroups.allowedBundles(sections: sections, bar: .expanded(showAlwaysHidden: false)),
            ["com.hidden", "com.visible"])
    }

    func test_expandedWithAlwaysHiddenStillOmitsForced() {
        XCTAssertEqual(
            MenuBarSectionGroups.allowedBundles(sections: sections, bar: .expanded(showAlwaysHidden: true)),
            ["com.always", "com.hidden", "com.visible"])
    }

    func test_theDeepestRevealCarriesForcedBundlesToo() {
        XCTAssertEqual(
            MenuBarSectionGroups.allowedBundles(sections: sections, bar: .everything),
            ["com.always", "com.forced", "com.hidden", "com.visible"])
    }
}

/// ⌘-drag drop → pinned section write decisions.
final class PinnedDragApplyTests: XCTestCase {

    func test_hitBundle_picksItemUnderPoint() {
        let items = [
            MenuBarInventoryItem(bundleIdentifier: "com.a", frame: CGRect(x: 100, y: 0, width: 22, height: 22)),
            MenuBarInventoryItem(bundleIdentifier: "com.b", frame: CGRect(x: 200, y: 0, width: 22, height: 22)),
        ]
        XCTAssertEqual(PinnedDragApply.hitBundle(at: CGPoint(x: 210, y: 11), in: items, excluding: nil), "com.b")
        XCTAssertNil(PinnedDragApply.hitBundle(at: CGPoint(x: 10, y: 11), in: items, excluding: nil))
    }

    func test_shouldApply_skipsSystemOwnersIgnoreLocksForcedHiddenAndNoChange() {
        XCTAssertFalse(PinnedDragApply.shouldApply(
            bundle: "com.apple.controlcenter", newSection: .hidden, current: .visible, ignoringDrags: []))
        XCTAssertFalse(PinnedDragApply.shouldApply(
            bundle: "com.app", newSection: .hidden, current: .visible, ignoringDrags: ["com.app"]))
        XCTAssertFalse(PinnedDragApply.shouldApply(
            bundle: "com.app", newSection: .visible, current: .forcedHidden, ignoringDrags: []))
        XCTAssertFalse(PinnedDragApply.shouldApply(
            bundle: "com.app", newSection: .hidden, current: .hidden, ignoringDrags: []))
        XCTAssertTrue(PinnedDragApply.shouldApply(
            bundle: "com.app", newSection: .hidden, current: .visible, ignoringDrags: []))
    }

    func test_sectionAtDrop_matchesLayoutResolver() {
        let arrow = CGRect(x: 490, y: 0, width: 20, height: 22)
        let always = CGRect(x: 300, y: 0, width: 20, height: 22)
        XCTAssertEqual(PinnedDragApply.section(of: CGRect(x: 600, y: 0, width: 22, height: 22),
                                               arrow: arrow, alwaysHidden: always, isLTR: true), .visible)
        XCTAssertEqual(PinnedDragApply.section(of: CGRect(x: 400, y: 0, width: 22, height: 22),
                                               arrow: arrow, alwaysHidden: always, isLTR: true), .hidden)
        XCTAssertEqual(PinnedDragApply.section(of: CGRect(x: 100, y: 0, width: 22, height: 22),
                                               arrow: arrow, alwaysHidden: always, isLTR: true), .alwaysHidden)
    }

    func test_isControlDrag_ownBundleOrSeparatorFrames() {
        let arrow = CGRect(x: 500, y: 1000, width: 20, height: 22)
        let always = CGRect(x: 300, y: 1000, width: 20, height: 22)
        XCTAssertTrue(PinnedDragApply.isControlDrag(startBundle: "com.dwarvesv.minimalbar",
                                                    ownBundle: "com.dwarvesv.minimalbar",
                                                    startPoint: .zero, arrow: nil, alwaysHidden: nil))
        XCTAssertTrue(PinnedDragApply.isControlDrag(startBundle: "com.other", ownBundle: "com.dwarvesv.minimalbar",
                                                    startPoint: CGPoint(x: 505, y: 1010),
                                                    arrow: arrow, alwaysHidden: always))
        XCTAssertTrue(PinnedDragApply.isControlDrag(startBundle: nil, ownBundle: "com.dwarvesv.minimalbar",
                                                    startPoint: CGPoint(x: 305, y: 1010),
                                                    arrow: arrow, alwaysHidden: always))
        XCTAssertFalse(PinnedDragApply.isControlDrag(startBundle: "com.other", ownBundle: "com.dwarvesv.minimalbar",
                                                     startPoint: CGPoint(x: 10, y: 10),
                                                     arrow: arrow, alwaysHidden: always))
    }

    func test_updatesAfterBoundaryMove_rezonesAppsAndSkipsForcedHidden() {
        let arrow = CGRect(x: 490, y: 0, width: 20, height: 22)
        let always = CGRect(x: 300, y: 0, width: 20, height: 22)
        let items = [
            MenuBarInventoryItem(bundleIdentifier: "com.visible", frame: CGRect(x: 600, y: 0, width: 22, height: 22)),
            MenuBarInventoryItem(bundleIdentifier: "com.nowHidden", frame: CGRect(x: 400, y: 0, width: 22, height: 22)),
            MenuBarInventoryItem(bundleIdentifier: "com.forced", frame: CGRect(x: 100, y: 0, width: 22, height: 22)),
            MenuBarInventoryItem(bundleIdentifier: "com.dwarvesv.minimalbar", frame: arrow),
        ]
        let current: [String: MenuBarSection] = [
            "com.visible": .visible,
            "com.nowHidden": .visible,
            "com.forced": .forcedHidden,
        ]
        let updates = PinnedDragApply.updatesAfterBoundaryMove(
            items: items, arrow: arrow, alwaysHidden: always, isLTR: true,
            excluding: "com.dwarvesv.minimalbar",
            currentSection: { current[$0] },
            ignoringDrags: [])
        XCTAssertEqual(updates.map(\.bundle), ["com.nowHidden"])
        XCTAssertEqual(updates.first?.section, .hidden)
    }

    // Icons that stay hidden report an old frame in the hidden zone. Moving the
    // arrow must not turn an always-hidden pin into a hidden one.
    func test_updatesAfterBoundaryMove_keepsAnAlwaysHiddenPinWhenItsFrameIsStale() {
        let arrow = CGRect(x: 490, y: 0, width: 20, height: 22)
        let always = CGRect(x: 300, y: 0, width: 20, height: 22)
        let items = [
            MenuBarInventoryItem(bundleIdentifier: "com.always", frame: CGRect(x: 400, y: 0, width: 22, height: 22)),
            MenuBarInventoryItem(bundleIdentifier: "com.nowHidden", frame: CGRect(x: 400, y: 0, width: 22, height: 22)),
        ]
        let current: [String: MenuBarSection] = [
            "com.always": .alwaysHidden,
            "com.nowHidden": .visible,
        ]
        let updates = PinnedDragApply.updatesAfterBoundaryMove(
            items: items, arrow: arrow, alwaysHidden: always, isLTR: true,
            excluding: nil,
            currentSection: { current[$0] },
            ignoringDrags: [])
        XCTAssertEqual(updates.map(\.bundle), ["com.nowHidden"])
        XCTAssertEqual(updates.first?.section, .hidden)
    }

    // The picture still shows AndroMeld in always-hidden. MenuBarAgent has already
    // recorded it between the arrow and the separator, so the pin follows the number.
    // An icon whose number is still past the separator stays always-hidden.
    func test_updatesAfterBoundaryMove_trustsTheMenuBarAgentNumberOverAStaleFrame() {
        let arrow = CGRect(x: 490, y: 0, width: 20, height: 22)
        let always = CGRect(x: 300, y: 0, width: 20, height: 22)
        let items = [
            MenuBarInventoryItem(bundleIdentifier: "com.stayed", frame: CGRect(x: 100, y: 0, width: 22, height: 22)),
        ]
        let current: [String: MenuBarSection] = [
            "com.moved": .alwaysHidden,
            "com.stayed": .alwaysHidden,
        ]
        let updates = PinnedDragApply.updatesAfterBoundaryMove(
            items: items, arrow: arrow, alwaysHidden: always, isLTR: true,
            excluding: nil,
            currentSection: { current[$0] },
            ignoringDrags: [],
            positions: ["com.moved": 448, "com.stayed": 514],
            arrowPosition: 300,
            separatorPosition: 482)
        XCTAssertEqual(updates.map(\.bundle), ["com.moved"])
        XCTAssertEqual(updates.first?.section, .hidden)
    }

    func test_trailingPositions_putTheSmallerNumberOnTheVisibleSide() {
        let positions = MenuBarTrailingPositions(values: [
            "status:com.dwarvesv.minimalbar::hiddenbar_expandcollapse": 379,
            "status:com.dwarvesv.minimalbar::hiddenbar_terminate": 386,
            "status:com.tencent.xinWeChat::Item-0": 341,
            "status:com.jetbrains.toolbox::Item-0": 418,
            "status:com.tw93.MoleApp::Item-1": 176,
            "status:com.tw93.MoleApp::com.tw93.MoleApp.menuBarStatusItem": 139,
        ])
        XCTAssertEqual(positions.mostVisiblePosition(bundle: "com.tw93.MoleApp"), 139)
        let inventory = positions.replacingFrames(in: [
            makeItem(bundleIdentifier: "com.tencent.xinWeChat", x: 100),
            makeItem(bundleIdentifier: "com.jetbrains.toolbox", x: 2000),
        ])
        let arrow = CGRect(x: -379, y: 0, width: 16, height: 24)
        let separator = CGRect(x: -386, y: 0, width: 1, height: 24)
        let layout = MenuBarLayoutResolver.resolve(inventory: inventory,
                                                   separatorFrame: arrow,
                                                   alwaysHiddenSeparatorFrame: separator,
                                                   isLTR: true,
                                                   excludingBundle: "com.dwarvesv.minimalbar")
        XCTAssertEqual(layout.sections["com.tencent.xinWeChat"], .visible)
        XCTAssertEqual(layout.sections["com.jetbrains.toolbox"], .alwaysHidden)
    }

    func test_launch_emptyStoreSeedsFromTheAgent() {
        let agent = [
            MenuBarPositionSync.arrowKey: 395.0,
            "status:com.tencent.xinWeChat::Item-0": 341.0,
        ]
        let result = MenuBarPositionSync.launch(store: [:], agent: agent)
        XCTAssertEqual(result.store, agent)
        XCTAssertEqual(result.agent, agent)
    }

    func test_launch_storedPositionOverwritesTheAgent() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 395, wechat: 300],
            agent: [arrow: 410, wechat: 341])
        XCTAssertEqual(result.agent[wechat], 300)
        XCTAssertEqual(result.agent[arrow], 395)
        XCTAssertEqual(result.store[wechat], 300)
    }

    func test_launch_positionOnlyInTheStoreIsWrittenToTheAgent() {
        let arrow = MenuBarPositionSync.arrowKey
        let gone = "status:com.example.gone::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 395, gone: 200],
            agent: [arrow: 395])
        XCTAssertEqual(result.agent[gone], 200)
    }

    func test_launch_newIconSitsJustRightOfTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let fresh = "status:com.example.new::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 395, wechat: 341],
            agent: [arrow: 395, wechat: 341, fresh: 48000])
        XCTAssertEqual(result.agent[fresh], 405)
        XCTAssertEqual(result.store[fresh], 405)
        XCTAssertEqual(result.agent[wechat], 341)
    }

    // A pin already says always hidden or hidden. A macOS far-drop number is
    // not a placement: always hidden goes past the separator, hidden goes
    // beside the arrow.
    func test_launch_farDropGoesToItsPinnedSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let fancy = "status:li.chih.mac.fancytool::FancyTool_Hidder_Main"
        let tucked = "status:com.telunkey.TelunKey::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 328, separator: 522, "status:com.tencent.xinWeChat::Item-0": 305],
            agent: [arrow: 328, separator: 522, "status:com.tencent.xinWeChat::Item-0": 305,
                    fancy: 47000, tucked: 48600],
            sections: ["li.chih.mac.fancytool": .alwaysHidden, "com.telunkey.TelunKey": .hidden,
                       "com.tencent.xinWeChat": .visible])
        XCTAssertEqual(result.agent[fancy], 554)
        XCTAssertEqual(result.store[fancy], 554)
        XCTAssertEqual(result.agent[tucked], 338)
        XCTAssertGreaterThan(result.agent[fancy] ?? 0, 522)
        XCTAssertEqual(result.agent[separator], 522)
    }

    // The same icon was already written onto the clock side of the arrow.
    // Launch puts it back just past the always-hidden separator.
    func test_launch_putsAnAlwaysHiddenIconBackPastTheSeparator() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let fancy = "status:li.chih.mac.fancytool::FancyTool_Hidder_Main"
        let klack = "status:com.henrikruscon.Klack::Klack"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 328, separator: 522, fancy: 321.734375, klack: 598],
            agent: [arrow: 328, separator: 522, fancy: 321.734375, klack: 598],
            sections: ["li.chih.mac.fancytool": .alwaysHidden, "com.henrikruscon.Klack": .alwaysHidden])
        XCTAssertGreaterThan(result.agent[fancy] ?? 0, 522)
        XCTAssertEqual(result.store[fancy], result.agent[fancy])
        XCTAssertEqual(result.agent[separator], 522)
        XCTAssertEqual(result.agent[klack], 598)
    }

    // Moving the arrow past WeChat must not also scoop up a stack of icons
    // that were written onto one number beside the old arrow.
    func test_launch_leavesAStackedPositionWhereItIsWhenTheArrowMoves() {
        let arrow = MenuBarPositionSync.arrowKey
        let one = "status:com.example.one::Item-0"
        let two = "status:com.example.two::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 328, wechat: 305, one: 321.734375, two: 321.734375,
                    "status:com.larksuite.feishu.ka.saxmsa667.mac.helper::Item-0": 273],
            agent: [arrow: 328, wechat: 305, one: 321.734375, two: 321.734375,
                    "status:com.larksuite.feishu.ka.saxmsa667.mac.helper::Item-0": 273],
            sections: ["com.tencent.xinWeChat": .hidden])
        XCTAssertEqual(result.agent[one], 321.734375)
        XCTAssertEqual(result.agent[two], 321.734375)
        XCTAssertLessThan(result.agent[arrow] ?? 0, 305)
    }

    // MenuBarAgent is the list of icons. A bundle it has and we have not pinned
    // takes the section its position falls in. A pin already stored stays.
    func test_roster_takesUnpinnedIconsFromMenuBarAgent() {
        let positions = [
            MenuBarPositionSync.arrowKey: 289.0,
            MenuBarPositionSync.separatorKey: 482.0,
            "status:com.yetone.magpie::Item-0": 288.5,
            "status:com.lab421.forel::Item-0": 600.0,
            "status:com.nssurge.surge-mac::Item-0": 362.0,
            "status:com.jetbrains.toolbox::Item-0": 900.0,
            "status:com.jetbrains.toolbox::Item-1": 200.0,
        ]
        let roster = MenuBarPositionSync.roster(positions: positions, pins: [
            "com.nssurge.surge-mac": .hidden,
        ])
        XCTAssertEqual(roster["com.yetone.magpie"], .visible)
        XCTAssertEqual(roster["com.lab421.forel"], .alwaysHidden)
        XCTAssertEqual(roster["com.jetbrains.toolbox"], .visible)
        XCTAssertEqual(roster["com.nssurge.surge-mac"], .hidden)
    }

    // A new icon has no saved position, so the spot MenuBarAgent dropped it on
    // is not a section yet. An icon already in the store still takes its section.
    func test_roster_doesNotPinANewIconFromWhereMenuBarAgentDroppedIt() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let positions = [arrow: 319.25, MenuBarPositionSync.separatorKey: 524, surge: 320, omlx: 335]
        let known = MenuBarPositionSync.statusBundles(in: [arrow: 319.25, surge: 320])
        let roster = MenuBarPositionSync.roster(positions: positions, pins: [:], onlyBundles: known)
        XCTAssertNil(roster["app.omlx"])
        XCTAssertEqual(roster["com.nssurge.surge-mac"], .hidden)
    }

    func test_launch_systemModuleIsNotMovedBesideTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let result = MenuBarPositionSync.launch(
            store: [arrow: 395],
            agent: [arrow: 395, "module:Clock": 0])
        XCTAssertEqual(result.agent["module:Clock"], 0)
        XCTAssertEqual(result.store["module:Clock"], 0)
    }

    func test_launch_ownControlIsNotTreatedAsANewIcon() {
        let arrow = MenuBarPositionSync.arrowKey
        let duplicate = "status:Hidden Bar::hiddenbar_expandcollapse"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 395, "status:com.tencent.xinWeChat::Item-0": 341],
            agent: [arrow: 395, "status:com.tencent.xinWeChat::Item-0": 341, duplicate: 872])
        XCTAssertNil(result.agent[duplicate], "autosave ghosts are stripped before sync")
    }

    func test_sanitizePositionTable_removesLegacyHiddenBarControls() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let raw = [
            arrow: 280.0,
            wechat: 50.0,
            "status:Hidden Bar::hiddenbar_expandcollapse": 49_600,
            "status:Hidden Bar::hiddenbar_terminate": 49_700,
        ]
        let clean = MenuBarPositionSync.sanitizePositionTable(raw)
        XCTAssertEqual(clean, [arrow: 280, wechat: 50])
    }

    // The hidden-section control is the right edge of that section. An icon
    // pinned hidden but sitting clock-side of the arrow stays put; the arrow
    // moves into the gap just clock-side of it.
    func test_launch_putsTheHiddenControlOnTheRightEdgeOfThatSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 343, surge: 339, wechat: 305],
            agent: [arrow: 343, surge: 339, wechat: 305],
            sections: ["com.nssurge.surge-mac": .hidden, "com.tencent.xinWeChat": .visible])
        XCTAssertEqual(result.agent[arrow], 322)
        XCTAssertEqual(result.store[arrow], 322)
        XCTAssertEqual(result.agent[surge], 339)
        XCTAssertEqual(result.agent[wechat], 305)
    }

    func test_launch_putsTheAlwaysHiddenControlOnTheRightEdgeOfThatSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let jetty = "status:co.hypercritical.JettyPro::Item-0"
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 343, separator: 700, jetty: 600, surge: 400],
            agent: [arrow: 343, separator: 700, jetty: 600, surge: 400],
            sections: ["co.hypercritical.JettyPro": .alwaysHidden, "com.nssurge.surge-mac": .hidden])
        XCTAssertEqual(result.agent[separator], 500)
        XCTAssertEqual(result.store[separator], 500)
        XCTAssertEqual(result.agent[arrow], 343)
        XCTAssertEqual(result.agent[jetty], 600)
    }

    func test_launch_leavesAControlThatIsAlreadyTheRightEdge() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 343, surge: 400, wechat: 305],
            agent: [arrow: 343, surge: 400, wechat: 305],
            sections: ["com.nssurge.surge-mac": .hidden, "com.tencent.xinWeChat": .visible])
        XCTAssertEqual(result.agent[arrow], 343)
    }

    // Folders Mini has no pin, so it stays shown. Moving the arrow past it
    // must not leave that icon on the hidden side.
    func test_launch_keepsAnUnpinnedIconOnTheClockSideOfTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let folders = "status:com.minttype.folders-mini::Item-0"
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.launch(
            store: [arrow: 322, folders: 341, surge: 339, wechat: 305],
            agent: [arrow: 322, folders: 341, surge: 339, wechat: 305],
            sections: ["com.nssurge.surge-mac": .hidden, "com.tencent.xinWeChat": .visible])
        XCTAssertEqual(result.agent[arrow], 322)
        XCTAssertEqual(result.agent[surge], 339)
        XCTAssertEqual(result.agent[folders], 313.5)
        XCTAssertEqual(result.store[folders], 313.5)
        XCTAssertEqual(result.agent[wechat], 305)
    }

    func test_pull_knownIconKeepsTheSavedNumber() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.pull(
            store: [arrow: 395, wechat: 341],
            agent: [arrow: 395, wechat: 320])
        XCTAssertEqual(result.store[wechat], 341)
        XCTAssertEqual(result.agent[wechat], 341, "MenuBarAgent's own move is written back")
    }

    func test_controlRelayout_putsVisibleIconsClockSideOfTheAgentArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 343.0, surge: 339.0, wechat: 305.0]
        let agent = [arrow: 360.0, surge: 339.0, wechat: 370.0]
        let pins = ["com.nssurge.surge-mac": MenuBarSection.hidden, "com.tencent.xinWeChat": MenuBarSection.visible]
        let result = MenuBarPositionSync.controlRelayoutResult(store: store, agent: agent, sections: pins,
                                                               movedControls: [arrow])
        XCTAssertLessThan(result.agent[wechat]!, result.agent[arrow]!)
        XCTAssertGreaterThan(result.agent[surge]!, result.agent[arrow]!)
        XCTAssertEqual(result.agent[wechat], 10)
    }

    func test_renumberFromAgentOrder_readsMenuBarOrderThenWritesSlots() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let jetty = "status:co.hypercritical.JettyPro::Item-0"
        let agent = [arrow: 320.0, separator: 580.0, wechat: 50.0, surge: 340.0, jetty: 650.0]
        let pins = ["com.nssurge.surge-mac": MenuBarSection.hidden,
                    "co.hypercritical.JettyPro": MenuBarSection.alwaysHidden]
        let result = MenuBarPositionSync.renumberFromAgentOrder(agent: agent, sections: pins)
        XCTAssertEqual(result.agent[arrow], 320)
        XCTAssertEqual(result.agent[separator], 580)
        XCTAssertEqual(result.agent[wechat], 10, "clock-side order preserved")
        XCTAssertEqual(result.agent[surge], 330, "hidden band sorted by agent numbers")
        XCTAssertEqual(result.agent[jetty], 590, "always-hidden past separator")
    }

    func test_launchRegionLayout_movesPinnedAppIntoItsSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let pins = ["com.nssurge.surge-mac": MenuBarSection.hidden]
        let launched = MenuBarPositionSync.launch(
            store: [arrow: 400, separator: 600, surge: 150],
            agent: [arrow: 400, separator: 600, surge: 150],
            sections: pins)
        let result = MenuBarPositionSync.launchRegionLayout(launched, sections: pins)
        let slot = result.agent[surge]!
        XCTAssertGreaterThan(slot, 400)
        XCTAssertLessThan(slot, 600)
    }

    func test_adoptKeysForDrag_picksSoleMovedBundle() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 300.0, surge: 320.0, wechat: 50.0]
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 324.0, surge: 340.0, wechat: 50.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [surge])
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_prefersLargerStoreDriftAmongSessionMoves() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 300.0, surge: 320.0, wechat: 50.0]
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 300.0, surge: 360.0, wechat: 52.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [surge])
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_withoutSession_ignoresManyStoreDrifts() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        MenuBarPositionSync.endDragSession()
        let store = [arrow: 300.0, surge: 320.0, wechat: 50.0]
        let agent = [arrow: 300.0, surge: 340.0, wechat: 55.0]
        XCTAssertTrue(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent).isEmpty)
    }

    func test_adoptKeysForDrag_whenAgentCommittedBeforeSession_usesPrefsLagOnly() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 359.0, separator: 579.0, corp: 231.0, wechat: 55.0]
        let agent = [arrow: 359.0, separator: 579.0, corp: 725.0, wechat: 55.0]
        MenuBarPositionSync.beginDragSession(agent: agent, store: store)
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [corp])
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_dragToVisible_whenAgentCommittedBeforeSession() {
        let arrow = MenuBarPositionSync.arrowKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let store = [arrow: 380.0, corp: 231.0]
        let agent = [arrow: 380.0, corp: 348.0]
        MenuBarPositionSync.beginDragSession(agent: agent, store: store)
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [corp])
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_prefsLag_adoptsTheDominantBundle() {
        let arrow = MenuBarPositionSync.arrowKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let store = [arrow: 380.0, corp: 231.0, omlx: 500.0]
        let agent = [arrow: 380.0, corp: 571.0, omlx: 414.0]
        MenuBarPositionSync.beginDragSession(agent: agent, store: store)
        XCTAssertEqual(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent), [corp])
        MenuBarPositionSync.endDragSession()
    }

    func test_iconKeysWithPinnedSectionDrift_corplinkPastSeparator() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 348.0, separator: 534.0, corp: 231.0, wechat: 50.0]
        let agent = [arrow: 348.0, separator: 534.0, corp: 714.0, wechat: 55.0]
        let keys = MenuBarPositionSync.iconKeysWithPinnedSectionDrift(
            in: agent, store: store,
            sections: ["com.volcengine.corplink": .hidden, "com.tencent.xinWeChat": .visible])
        XCTAssertEqual(keys, [corp])
    }

    func test_adoptKeysForDrag_pinnedSectionDriftWhenSessionEmpty() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 348.0, separator: 534.0, corp: 231.0, wechat: 50.0]
        let agent = [arrow: 348.0, separator: 534.0, corp: 714.0, wechat: 55.0]
        let defaults = AppDefaults.store
        let prior = defaults.dictionary(forKey: UserDefaultsPinnedSections.key)
        defaults.set(
            ["com.volcengine.corplink": MenuBarSection.hidden.rawValue,
             "com.tencent.xinWeChat": MenuBarSection.visible.rawValue],
            forKey: UserDefaultsPinnedSections.key)
        defer {
            if let prior { defaults.set(prior, forKey: UserDefaultsPinnedSections.key) }
            else { defaults.removeObject(forKey: UserDefaultsPinnedSections.key) }
        }
        MenuBarPositionSync.beginDragSession(agent: agent, store: store)
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [corp])
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_sessionMotionWinsOverStalePrefs() {
        let arrow = MenuBarPositionSync.arrowKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let atStart = [arrow: 300.0, corp: 571.0, omlx: 500.0]
        let store = [arrow: 300.0, corp: 231.0, omlx: 500.0]
        MenuBarPositionSync.beginDragSession(agent: atStart, store: store)
        let agent = [arrow: 300.0, corp: 571.0, omlx: 396.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [omlx])
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_storeBaseline_skipsAmbiguousSmallDrifts() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 300.0, surge: 320.0, wechat: 50.0]
        let agent = [arrow: 300.0, surge: 328.0, wechat: 56.0]
        MenuBarPositionSync.beginDragSession(agent: agent)
        XCTAssertTrue(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent).isEmpty)
        MenuBarPositionSync.endDragSession()
    }

    func test_adoptKeysForDrag_sessionEmpty_adoptsDominantStoreDrift() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let atDrop = [arrow: 348.0, separator: 534.0, corp: 720.0, wechat: 55.0, omlx: 348.0]
        let store = [arrow: 348.0, separator: 534.0, corp: 231.0, wechat: 50.0, omlx: 500.0]
        MenuBarPositionSync.beginDragSession(agent: atDrop, store: store)
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: atDrop)
        XCTAssertEqual(adopted, [corp])
        MenuBarPositionSync.endDragSession()
    }

    func test_dragPointerMoved_ignoresAClickThatStaysPut() {
        let start = CGPoint(x: 400, y: 12)
        XCTAssertFalse(MenuBarPositionSync.dragPointerMoved(from: start, to: start))
        XCTAssertFalse(MenuBarPositionSync.dragPointerMoved(from: start, to: CGPoint(x: 400.4, y: 12.2)))
        XCTAssertTrue(MenuBarPositionSync.dragPointerMoved(from: start, to: CGPoint(x: 430, y: 12)))
        XCTAssertFalse(MenuBarPositionSync.dragPointerMoved(from: nil, to: start))
    }

    func test_pressWasDrag_keepsADragTheMonitorSawMove() {
        let start = CGPoint(x: 400, y: 12)
        XCTAssertTrue(MenuBarPositionSync.pressWasDrag(monitorMoved: true, start: start, end: start))
        XCTAssertTrue(MenuBarPositionSync.pressWasDrag(monitorMoved: false, start: start, end: CGPoint(x: 430, y: 12)))
        XCTAssertFalse(MenuBarPositionSync.pressWasDrag(monitorMoved: false, start: start, end: start))
    }

    func test_adoptKeysForDrag_doesNotTakeNeighborWhenTheGrabbedIconStayed() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let monocle = "status:dk.heyiam.monocle::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let atStart = [arrow: 317.0, separator: 575.0, monocle: 319.0, wechat: 50.0]
        let store = atStart
        MenuBarPositionSync.beginDragSession(agent: atStart, store: store)
        MenuBarPositionSync.setPreferredDragBundle("com.tencent.xinWeChat")
        let agent = [arrow: 317.0, separator: 575.0, monocle: 427.0, wechat: 50.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertTrue(adopted.isEmpty, "a reflow of monocle is not a drag of the icon under the pointer")
        XCTAssertEqual(store[monocle], 319)
        MenuBarPositionSync.endDragSession()
        MenuBarPositionSync.setPreferredDragBundle(nil)
    }

    func test_adoptKeysForDrag_takesTheMovedIconWhenThePressMoved() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let monocle = "status:dk.heyiam.monocle::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let atStart = [arrow: 317.0, separator: 607.0, monocle: 319.0, wechat: 50.0]
        MenuBarPositionSync.beginDragSession(agent: atStart, store: atStart)
        MenuBarPositionSync.setPreferredDragBundle("com.tencent.xinWeChat")
        MenuBarPositionSync.noteMenuBarPressMoved()
        let agent = [arrow: 317.0, separator: 607.0, monocle: 427.0, wechat: 50.0]
        XCTAssertEqual(MenuBarPositionSync.adoptKeysForDrag(store: atStart, agent: agent), [monocle])
        MenuBarPositionSync.menuBarPressDidMove = false
        MenuBarPositionSync.endDragSession()
        MenuBarPositionSync.setPreferredDragBundle(nil)
    }

    func test_adoptKeysForDrag_keepsGrabbedIconWhenANeighborMovesFarther() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let klack = "status:com.henrikruscon.Klack::Klack"
        let andfiles = "status:com.catchingnow.andfiles::Item-0"
        let store = [arrow: 317.0, separator: 607.0, surge: 351.0, klack: 543.0, andfiles: 542.5]
        MenuBarPositionSync.beginDragSession(agent: store, store: store)
        MenuBarPositionSync.setPreferredDragBundle("com.nssurge.surge-mac")
        MenuBarPositionSync.noteMenuBarPressMoved()
        MenuBarPositionSync.deferNeighborAdoptUntil = Date().timeIntervalSinceReferenceDate + 10
        defer {
            MenuBarPositionSync.deferNeighborAdoptUntil = 0
            MenuBarPositionSync.menuBarPressDidMove = false
            MenuBarPositionSync.setPreferredDragBundle(nil)
            MenuBarPositionSync.endDragSession()
        }
        let agent = [arrow: 317.0, separator: 457.0, surge: 391.0, klack: 400.0, andfiles: 535.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [surge])
        let restore = MenuBarPositionSync.savedSlotsOfUndraggedIcons(
            store: store, agent: agent, except: adopted)
        XCTAssertEqual(restore[separator], 607)
        XCTAssertEqual(restore[klack], 543)
        XCTAssertNil(restore[surge])
    }

    func test_adoptKeysForDrag_doesNotSaveANeighborWhileTheGrabbedSlotIsLanding() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let klack = "status:com.henrikruscon.Klack::Klack"
        let store = [arrow: 317.0, separator: 607.0, surge: 351.0, klack: 543.0]
        MenuBarPositionSync.beginDragSession(agent: store, store: store)
        MenuBarPositionSync.setPreferredDragBundle("com.nssurge.surge-mac")
        MenuBarPositionSync.noteMenuBarPressMoved()
        MenuBarPositionSync.deferNeighborAdoptUntil = Date().timeIntervalSinceReferenceDate + 10
        defer {
            MenuBarPositionSync.deferNeighborAdoptUntil = 0
            MenuBarPositionSync.menuBarPressDidMove = false
            MenuBarPositionSync.setPreferredDragBundle(nil)
            MenuBarPositionSync.endDragSession()
        }
        let neighborOnly = [arrow: 317.0, separator: 607.0, surge: 351.0, klack: 400.0]
        XCTAssertTrue(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: neighborOnly).isEmpty)
        let landed = [arrow: 317.0, separator: 457.0, surge: 391.0, klack: 400.0]
        XCTAssertEqual(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: landed), [surge])
    }

    func test_adoptKeysForDrag_stillTakesTheIconThePointerGrabbed() {
        let arrow = MenuBarPositionSync.arrowKey
        let monocle = "status:dk.heyiam.monocle::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let atStart = [arrow: 317.0, monocle: 319.0, wechat: 50.0]
        MenuBarPositionSync.beginDragSession(agent: atStart, store: atStart)
        MenuBarPositionSync.setPreferredDragBundle("dk.heyiam.monocle")
        let agent = [arrow: 317.0, monocle: 427.0, wechat: 50.0]
        XCTAssertEqual(MenuBarPositionSync.adoptKeysForDrag(store: atStart, agent: agent), [monocle])
        MenuBarPositionSync.endDragSession()
        MenuBarPositionSync.setPreferredDragBundle(nil)
    }

    func test_adoptKeysForDrag_prefersAccessibilityGrabBundleOverNeighborMotion() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let atStart = [arrow: 348.0, separator: 534.0, corp: 720.0, omlx: 278.0]
        let store = [arrow: 348.0, separator: 534.0, corp: 231.0, omlx: 278.0]
        MenuBarPositionSync.beginDragSession(agent: atStart, store: store)
        MenuBarPositionSync.setPreferredDragBundle("com.volcengine.corplink")
        let agent = [arrow: 348.0, separator: 534.0, corp: 720.0, omlx: 348.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [corp])
        MenuBarPositionSync.endDragSession()
    }

    func test_syncStoreMirroringAgent_keepsADraggedZeroSlot() {
        let arrow = MenuBarPositionSync.arrowKey
        let orca = "status:com.stablyai.orca.menu-bar::Item-0"
        let meso = "status:ac.meso.app::Item-0"
        let store = [arrow: 386.0, orca: 24.0, meso: 48.0]
        let agent = [arrow: 386.0, orca: 0, meso: 48.0]
        let mirrored = MenuBarPositionSync.syncStoreMirroringAgent(store: store, agent: agent)
        XCTAssertEqual(mirrored[orca], 0)
        XCTAssertEqual(mirrored[meso], 48.0)
    }

    func test_adoptKeysForDrag_moduleIconOnly() {
        let arrow = MenuBarPositionSync.arrowKey
        let focus = "module:FocusModes"
        let store = [arrow: 300.0, focus: 900.0]
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 300.0, focus: 920.0]
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [focus])
        MenuBarPositionSync.endDragSession()
    }

    func test_sectionUpdatesAfterIconDrag_followsDropPastArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let agent = [arrow: 400.0, surge: 420.0]
        let updates = MenuBarPositionSync.sectionUpdatesAfterIconDrag(
            positions: agent, adopted: [surge],
            sections: ["com.nssurge.surge-mac": .visible], ignoringDrags: [])
        XCTAssertEqual(updates.map(\.bundle), ["com.nssurge.surge-mac"])
        XCTAssertEqual(updates.first?.section, .hidden)
    }

    func test_sectionUpdatesAfterIconDrag_resolvesOwnerlessKeyThroughInventory() {
        let arrow = MenuBarPositionSync.arrowKey
        let ghost = "status:Item-0"
        defer { MenuBarPositionSync.anonymousBundleResolver = nil }
        MenuBarPositionSync.anonymousBundleResolver = { _, _, _, _ in "com.example.ghost" }
        let agent = [arrow: 300.0, ghost: 400.0]
        let updates = MenuBarPositionSync.sectionUpdatesAfterIconDrag(
            positions: agent, adopted: [ghost],
            sections: [:], ignoringDrags: [])
        XCTAssertEqual(updates.map(\.bundle), ["com.example.ghost"])
        XCTAssertEqual(updates.first?.section, .hidden)
        // A resolver miss leaves the key unregioned, as before.
        MenuBarPositionSync.anonymousBundleResolver = { _, _, _, _ in nil }
        let missed = MenuBarPositionSync.sectionUpdatesAfterIconDrag(
            positions: agent, adopted: [ghost], sections: [:], ignoringDrags: [])
        XCTAssertTrue(missed.isEmpty)
    }

    func test_sectionUpdatesAfterIconDrag_promotesPlacedHiddenWhenAgentPastSeparator() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let agent = [arrow: 386.0, separator: 572.0, corp: 752.0]
        let defaults = AppDefaults.store
        let prior = defaults.stringArray(forKey: UserDefaultsPlacedSections.key)
        defaults.set(["com.volcengine.corplink"], forKey: UserDefaultsPlacedSections.key)
        defer {
            if let prior { defaults.set(prior, forKey: UserDefaultsPlacedSections.key) }
            else { defaults.removeObject(forKey: UserDefaultsPlacedSections.key) }
        }
        let updates = MenuBarPositionSync.sectionUpdatesAfterIconDrag(
            positions: agent, adopted: [corp],
            sections: ["com.volcengine.corplink": .hidden], ignoringDrags: [])
        XCTAssertEqual(updates.map(\.bundle), ["com.volcengine.corplink"])
        XCTAssertEqual(updates.first?.section, .alwaysHidden)
    }

    func test_promotePinnedSectionsFromAgent_corplinkPastSeparator() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let agent = [arrow: 348.0, separator: 534.0, corp: 763.0]
        let defaults = AppDefaults.store
        let priorPins = defaults.dictionary(forKey: UserDefaultsPinnedSections.key)
        defaults.set(["com.volcengine.corplink": MenuBarSection.hidden.rawValue],
                       forKey: UserDefaultsPinnedSections.key)
        defer {
            if let priorPins { defaults.set(priorPins, forKey: UserDefaultsPinnedSections.key) }
            else { defaults.removeObject(forKey: UserDefaultsPinnedSections.key) }
        }
        XCTAssertTrue(MenuBarPositionSync.promotePinnedSectionsFromAgent(agent: agent, store: agent))
        let pinned = UserDefaultsPinnedSections().sections["com.volcengine.corplink"]
        XCTAssertEqual(pinned, .alwaysHidden)
    }

    func test_dragPinnedAlignment_movesCorplinkIntoHiddenBand() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let table = [arrow: 386.0, separator: 572.0, corp: 752.0]
        let aligned = MenuBarPositionSync.dragPinnedAlignment(
            MenuBarPositionSync.Result(store: table, agent: table),
            sections: ["com.volcengine.corplink": .hidden])
        let slot = aligned.agent[corp]!
        XCTAssertGreaterThan(slot, 386.0)
        XCTAssertLessThan(slot, 572.0)
    }

    func test_dragPinnedAlignment_afterControlDropUsesAgentSlots() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let store = [arrow: 348.0, separator: 534.0, corp: 251.0]
        let agent = [arrow: 348.0, separator: 580.0, corp: 752.0]
        var merged = store
        merged[separator] = 580.0
        let aligned = MenuBarPositionSync.dragPinnedAlignment(
            MenuBarPositionSync.Result(store: merged, agent: agent),
            sections: ["com.volcengine.corplink": .hidden])
        let slot = aligned.agent[corp]!
        XCTAssertGreaterThan(slot, 348.0)
        XCTAssertLessThan(slot, 580.0)
    }

    func test_dragPinnedAlignment_movesOnlyMisplacedPinnedApp() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let pins = ["com.nssurge.surge-mac": MenuBarSection.hidden,
                    "com.tencent.xinWeChat": MenuBarSection.visible]
        let table = [arrow: 400.0, separator: 600.0, surge: 80.0, wechat: 50.0]
        let aligned = MenuBarPositionSync.dragPinnedAlignment(
            MenuBarPositionSync.Result(store: table, agent: table), sections: pins)
        XCTAssertEqual(aligned.agent[wechat], 50)
        XCTAssertGreaterThan(aligned.agent[surge]!, 400)
        XCTAssertLessThan(aligned.agent[surge]!, 600)
    }

    func test_movedControlKeys_detectsSeparatorDropFromSession() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let store = [arrow: 300.0, separator: 520.0]
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 300.0, separator: 580.0]
        XCTAssertEqual(MenuBarPositionSync.movedControlKeys(store: store, agent: agent), Set([separator]))
        MenuBarPositionSync.endDragSession()
    }

    func test_movedControlKeys_separatorDragWinsWhenIconsAlsoNudged() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 300.0, separator: 520.0, surge: 320.0]
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 300.0, separator: 580.0, surge: 322.0]
        XCTAssertEqual(MenuBarPositionSync.movedControlKeys(store: store, agent: agent), Set([separator]))
        XCTAssertTrue(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent).isEmpty)
        MenuBarPositionSync.endDragSession()
    }

    func test_movedControlKeys_shortIconMoveKeepsTheDropWhenTheSeparatorShifts() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 317.0, separator: 607.0, surge: 351.0]
        MenuBarPositionSync.setPreferredDragBundle(nil)
        MenuBarPositionSync.beginDragSession(agent: store, store: store)
        let agent = [arrow: 317.0, separator: 457.0, surge: 361.0]
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertEqual(adopted, [surge])
        let restore = MenuBarPositionSync.savedSlotsOfUndraggedIcons(
            store: store, agent: agent, except: adopted)
        XCTAssertEqual(restore[separator], 607)
        XCTAssertNil(restore[surge])
        MenuBarPositionSync.endDragSession()
    }

    func test_movedControlKeys_ignoresArrowNudgeDuringIconDrag() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 286.0, surge: 320.0]
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 324.0, surge: 340.0]
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
        MenuBarPositionSync.endDragSession()
    }

    func test_movedControlKeys_withoutSession_separatorStoreDriftIsNotADrag() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 348.0, separator: 568.0, surge: 320.0]
        let agent = [arrow: 348.0, separator: 682.0, surge: 340.0]
        MenuBarPositionSync.endDragSession()
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
    }

    func test_movedControlKeys_iconDragDoesNotSaveTheSeparator() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let store = [arrow: 317.0, separator: 607.0, surge: 351.0, omlx: 395.0]
        MenuBarPositionSync.setPreferredDragBundle(nil)
        MenuBarPositionSync.beginDragSession(agent: store, store: store)
        let agent = [arrow: 317.0, separator: 573.0, surge: 461.0, omlx: 535.0]
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
        let adopted = MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent)
        XCTAssertFalse(adopted.isEmpty)
        XCTAssertTrue(adopted.isSubset(of: [surge, omlx]))
        XCTAssertFalse(adopted.contains(separator))
        let restore = MenuBarPositionSync.savedSlotsOfUndraggedIcons(
            store: store, agent: agent, except: adopted)
        XCTAssertEqual(restore[separator], 607)
        XCTAssertEqual(restore[arrow], nil)
        for key in adopted { XCTAssertNil(restore[key]) }
        if !adopted.contains(surge) { XCTAssertEqual(restore[surge], 351) }
        if !adopted.contains(omlx) { XCTAssertEqual(restore[omlx], 395) }
        MenuBarPositionSync.endDragSession()
    }

    func test_movedControlKeys_reflowAcrossSeveralAppsIsNotAControlDrag() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let klack = "status:com.henrikruscon.Klack::Klack"
        let andfiles = "status:com.catchingnow.andfiles::Item-0"
        let store = [arrow: 317.0, separator: 607.0, surge: 351.0, klack: 543.0, andfiles: 542.5]
        MenuBarPositionSync.beginDragSession(agent: store, store: store)
        let agent = [arrow: 277.0, separator: 457.0, surge: 391.0, klack: 527.0, andfiles: 535.0]
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
        MenuBarPositionSync.endDragSession()
    }

    func test_movedControlKeys_grabbedIconWinsEvenWhenTheSeparatorMovesFarther() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 317.0, separator: 607.0, surge: 351.0]
        MenuBarPositionSync.beginDragSession(agent: store, store: store)
        MenuBarPositionSync.setPreferredDragBundle("com.nssurge.surge-mac")
        let agent = [arrow: 317.0, separator: 520.0, surge: 371.0]
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
        XCTAssertEqual(MenuBarPositionSync.adoptKeysForDrag(store: store, agent: agent), [surge])
        MenuBarPositionSync.endDragSession()
        MenuBarPositionSync.setPreferredDragBundle(nil)
    }

    func test_syncIconDrift_skipsManyBundles() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let a = "status:com.example.a::Item-0"
        let b = "status:com.example.b::Item-0"
        MenuBarPositionSync.endDragSession()
        UserDefaultsMenuBarPositions().values = [arrow: 300.0, separator: 500.0, a: 10.0, b: 20.0]
        let agent = [arrow: 300.0, separator: 500.0, a: 15.0, b: 25.0]
        XCTAssertFalse(MenuBarPositionSync.syncIconDriftFromAgent(agent: agent))
    }

    func test_controlMirrorStoreForTests_copiesAgentLayout() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let store = [arrow: 348.0, separator: 568.0, corp: 300.0]
        let agent = [arrow: 348.0, separator: 682.0, corp: 752.0]
        let mirrored = MenuBarPositionSync.controlMirrorStoreForTests(store: store, agent: agent)
        XCTAssertEqual(mirrored[separator], 682.0)
        XCTAssertEqual(mirrored[corp], 752.0)
    }

    func test_movedControlKeys_withoutSession_iconDriftOnlyIsNotAControlDrag() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 348.0, separator: 568.0, surge: 320.0]
        let agent = [arrow: 348.0, separator: 568.0, surge: 340.0]
        MenuBarPositionSync.endDragSession()
        XCTAssertTrue(MenuBarPositionSync.movedControlKeys(store: store, agent: agent).isEmpty)
    }

    func test_needsPull_ignoresSavedControlNumbers() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 286.0, surge: 320.0]
        let agent = [arrow: 324.0, surge: 320.0]
        XCTAssertFalse(MenuBarPositionSync.needsPull(store: store, agent: agent))
        let moved = [arrow: 286.0, surge: 340.0]
        XCTAssertTrue(MenuBarPositionSync.needsPull(store: moved, agent: agent))
    }

    func test_renumberLaunchResult_normalizesSlotsAfterLaunchMerge() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let jetty = "status:co.hypercritical.JettyPro::Item-0"
        let launched = MenuBarPositionSync.launch(
            store: [arrow: 395, separator: 580, wechat: 341, surge: 550, jetty: 620],
            agent: [arrow: 410, wechat: 360, surge: 565, jetty: 610])
        let result = MenuBarPositionSync.renumberLaunchResult(launched, sections: [:])
        XCTAssertEqual(result.agent[arrow], 395)
        XCTAssertEqual(result.agent[separator], 580)
        XCTAssertEqual(result.agent[wechat], 10)
        XCTAssertEqual(result.agent[surge], 405)
        XCTAssertEqual(result.agent[jetty], 590)
        XCTAssertEqual(result.store, result.agent)
    }

    func test_launchHonoringMenuBarAgent_stalePrefsDoNotPinArrowBeforeRenumber() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let corruptStore = [arrow: 184.0, separator: 520.0, wechat: 50.0, omlx: 200.0]
        let agent = [arrow: 360.0, separator: 580.0, wechat: 55.0, omlx: 396.0]
        let storeWins = MenuBarPositionSync.launch(store: corruptStore, agent: agent, sections: [:])
        let afterStoreWins = MenuBarPositionSync.launchRegionLayout(storeWins, sections: [:])
        XCTAssertEqual(afterStoreWins.agent[arrow]!, 184.0, accuracy: 0.001)

        let agentWins = MenuBarPositionSync.launchHonoringMenuBarAgent(
            store: corruptStore, agent: agent, sections: [:])
        let afterAgentWins = MenuBarPositionSync.launchRegionLayout(agentWins, sections: [:])
        XCTAssertEqual(afterAgentWins.agent[arrow]!, 360.0, accuracy: 0.001)
        XCTAssertLessThan(afterAgentWins.agent[wechat]!, afterAgentWins.agent[arrow]!)
        XCTAssertGreaterThan(afterAgentWins.agent[omlx]!, afterAgentWins.agent[arrow]!)
    }

    func test_renumberFromAgentOrder_crowdedHiddenBandStaysBelowSeparator() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        var agent: [String: Double] = [arrow: 395.0, separator: 727.0]
        for i in 0..<20 {
            agent["status:com.example.hidden\(i)::Item-0"] = 420.0 + Double(i) * 10.0
        }
        agent["status:com.example.past::Item-0"] = 800.0
        let result = MenuBarPositionSync.renumberFromAgentOrder(agent: agent, sections: [:])
        for (key, value) in result.agent where MenuBarPositionSync.arrowKey != key
            && MenuBarPositionSync.separatorKey != key {
            if agent[key]! > 727.0 {
                XCTAssertGreaterThan(value, 727.0)
            } else if agent[key]! > 395.0 {
                XCTAssertLessThan(value, 727.0)
            }
        }
        XCTAssertEqual(result.agent["status:com.example.past::Item-0"], 737.0)
    }

    func test_controlRelayout_separatorDropReslotsAlwaysHiddenPastIt() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let jetty = "status:co.hypercritical.JettyPro::Item-0"
        let fancy = "status:li.chih.mac.fancytool::FancyTool_Hidder_Main"
        let store = [arrow: 320.0, separator: 520.0, jetty: 600.0, fancy: 560.0]
        let agent = [arrow: 320.0, separator: 580.0, jetty: 650.0, fancy: 620.0]
        let pins = ["co.hypercritical.JettyPro": MenuBarSection.alwaysHidden,
                    "li.chih.mac.fancytool": MenuBarSection.alwaysHidden]
        let result = MenuBarPositionSync.controlRelayoutResult(store: store, agent: agent, sections: pins,
                                                               movedControls: [separator])
        XCTAssertEqual(result.agent[separator], 580)
        XCTAssertEqual(result.agent[fancy], 590, "always-hidden pin stays past the separator")
        XCTAssertEqual(result.agent[jetty], 600, "always-hidden icon after the other always-hidden icon")
    }

    func test_controlRelayout_pinnedAlwaysHiddenPastSeparatorAfterSeparatorDrag() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let corp = "status:com.volcengine.corplink::Item-0"
        let store = [arrow: 348.0, separator: 568.0, corp: 682.0]
        let agent = [arrow: 348.0, separator: 682.0, corp: 650.0]
        let pins = ["com.volcengine.corplink": MenuBarSection.alwaysHidden]
        let result = MenuBarPositionSync.controlRelayoutResult(store: store, agent: agent, sections: pins,
                                                               movedControls: [separator])
        XCTAssertEqual(result.agent[separator], 682)
        XCTAssertGreaterThan(result.agent[corp]!, result.agent[separator]!)
    }

    func test_controlRelayout_renumbersEveryIconClockSideOfTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let a = "status:com.example.a::Item-0"
        let b = "status:com.example.b::Item-0"
        let store = [arrow: 400.0, a: 305.0, b: 360.0]
        let agent = [arrow: 420.0, a: 305.0, b: 360.0]
        let result = MenuBarPositionSync.controlRelayoutResult(store: store, agent: agent, sections: [:],
                                                               movedControls: [arrow])
        XCTAssertEqual(result.agent[a], 10)
        XCTAssertEqual(result.agent[b], 20)
        XCTAssertEqual(result.agent[arrow], 420)
    }

    func test_dragLooksCommitted_sessionOrStoreDrift() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        MenuBarPositionSync.beginDragSession(agent: [arrow: 300, surge: 320])
        XCTAssertTrue(MenuBarPositionSync.dragLooksCommitted(
            agent: [arrow: 300, surge: 340], store: [arrow: 300, surge: 320]))
        XCTAssertTrue(MenuBarPositionSync.dragLooksCommitted(
            agent: [arrow: 300, surge: 340], store: [:]))
        MenuBarPositionSync.endDragSession()
        XCTAssertTrue(MenuBarPositionSync.dragLooksCommitted(
            agent: [arrow: 300, surge: 340], store: [arrow: 300, surge: 320]))
        XCTAssertFalse(MenuBarPositionSync.dragLooksCommitted(
            agent: [arrow: 300, surge: 320], store: [arrow: 300, surge: 320]))
    }

    func test_controlsMovedBetween_findsWhichControlTheAgentDropped() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        XCTAssertEqual(
            MenuBarPositionSync.controlsMovedBetween(
                store: [arrow: 320, separator: 520],
                agent: [arrow: 320, separator: 580]),
            [separator])
        XCTAssertTrue(MenuBarPositionSync.controlsMovedBetween(
            store: [arrow: 320, separator: 520],
            agent: [arrow: 320, separator: 520]).isEmpty)
    }

    func test_draggedKeys_areTheNumbersMenuBarAgentChanged() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let miwork = "status:com.larksuite.feishu.ka.saxmsa667.mac.helper::Item-0"
        let store = [arrow: 286.0, surge: 320.0, miwork: 243.0]
        let agent = [arrow: 324.0, surge: 320.0, miwork: 281.0]
        let keys = MenuBarPositionSync.draggedKeys(store: store, agent: agent)
        XCTAssertEqual(keys, [arrow, miwork])
        let kept = MenuBarPositionSync.keysKeptFromDrag(keys)
        XCTAssertEqual(kept, [miwork], "a drag must not carry the hidden control to a new number")
        let saved = MenuBarPositionSync.keepingDragged(store, agent: agent, keys: kept)
        XCTAssertEqual(saved[miwork], 281)
        XCTAssertEqual(saved[arrow], 286)
        XCTAssertEqual(saved[surge], 320)
        let restored = MenuBarPositionSync.pull(store: saved, agent: agent).agent
        XCTAssertEqual(restored[arrow], 286)
        XCTAssertEqual(restored[miwork], 281)
        XCTAssertTrue(MenuBarPositionSync.stillAcceptingDrag(until: 11.5, now: 10.5))
        XCTAssertFalse(MenuBarPositionSync.stillAcceptingDrag(until: 10, now: 10.5))
        let staleCache = store
        let dropped = MenuBarPositionSync.agentAfterDrag(store: store, file: agent, cache: staleCache)
        XCTAssertEqual(dropped?[miwork], 281, "the file has the drop when the cache is still the old numbers")
        XCTAssertTrue(MenuBarPositionSync.pointerMoved(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 8, y: 0)))
        XCTAssertFalse(MenuBarPositionSync.pointerMoved(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 1, y: 0)))
    }

    func test_placing_shownIconSitsOnTheClockSideOfTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let result = MenuBarPositionSync.placing(.visible, of: "com.tencent.xinWeChat",
                                                 store: [arrow: 300, wechat: 326],
                                                 agent: [arrow: 300, wechat: 326])
        XCTAssertEqual(result.agent[wechat], 268)
        XCTAssertEqual(result.store[wechat], 268)
    }

    func test_placing_hiddenIconSitsJustPastTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let result = MenuBarPositionSync.placing(.hidden, of: "com.nssurge.surge-mac",
                                                 store: [arrow: 286, surge: 200],
                                                 agent: [arrow: 286, surge: 200, "status:com.other::Item-0": 320])
        XCTAssertEqual(result.agent[surge], 303)
        XCTAssertEqual(result.store[surge], 303)
    }

    func test_pull_newIconSlotsFirstInHiddenBandBesideArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let neighbor = "status:com.neighbor::Item-0"
        let omlx = "status:app.omlx::Item-0"
        let result = MenuBarPositionSync.pull(
            store: [arrow: 319.25, neighbor: 318.5],
            agent: [arrow: 319.25, neighbor: 318.5, omlx: 335])
        XCTAssertEqual(result.agent[omlx], 329.25, "first hidden-band slot past the arrow")
        XCTAssertEqual(result.store[omlx], 329.25)
        let pinned = MenuBarPositionSync.roster(positions: result.agent, pins: [:])
        XCTAssertEqual(pinned["app.omlx"], .hidden)
    }

    func test_pull_newPinnedHiddenIconSlotsBesideArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let omlx = "status:app.omlx::Item-0"
        let result = MenuBarPositionSync.pull(
            store: [arrow: 319.25],
            agent: [arrow: 319.25, omlx: 335],
            sections: ["app.omlx": .hidden])
        XCTAssertEqual(result.agent[omlx], 329.25)
        XCTAssertEqual(result.store[omlx], 329.25)
    }

    func test_pull_newIconIsWrittenBackInHiddenBand() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let fresh = "status:com.example.new::Item-0"
        let result = MenuBarPositionSync.pull(
            store: [arrow: 395, wechat: 341],
            agent: [arrow: 395, wechat: 341, fresh: 48000])
        XCTAssertEqual(result.agent[fresh], 405)
        XCTAssertEqual(result.store[fresh], 405)
    }

    func test_launchHonoringMenuBarAgent_keepsSavedArrowWhenAgentParkedOnModules() {
        let arrow = MenuBarPositionSync.arrowKey
        let sep = MenuBarPositionSync.separatorKey
        let result = MenuBarPositionSync.launchHonoringMenuBarAgent(
            store: [arrow: 348, sep: 551],
            agent: [arrow: 15, sep: 551, "status:com.example.a::Item-0": 330])
        XCTAssertEqual(result.store[arrow], 348)
        XCTAssertEqual(result.agent[arrow], 348)
        XCTAssertEqual(result.store[sep], 551)
    }

    func test_pull_missingStoreKeys_keepDistinctAgentSlots() {
        let arrow = MenuBarPositionSync.arrowKey
        let a = "status:com.example.a::Item-0"
        let b = "status:com.example.b::Item-0"
        let result = MenuBarPositionSync.pull(
            store: [arrow: 395],
            agent: [arrow: 395, a: 330, b: 360])
        XCTAssertEqual(result.store[a], 330)
        XCTAssertEqual(result.store[b], 360)
        XCTAssertNotEqual(result.store[a], result.store[b])
    }

    func test_slotFirstInHiddenBand_usesArrowPlusStepWhenFree() {
        let slot = MenuBarPositionSync.slotFirstInHiddenBand(
            arrow: 300, separator: 520,
            positions: [300, 250, 360, 400])
        XCTAssertEqual(slot, 310)
    }

    func test_slotFirstInHiddenBand_sitsInTheGapWhenStepTaken() {
        let slot = MenuBarPositionSync.slotFirstInHiddenBand(
            arrow: 300, separator: 520,
            positions: [300, 310, 360, 400])
        XCTAssertEqual(slot, 320)
    }

    func test_rehomeIconsWithoutARealSlot_putsThemBesideTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let fresh = "status:com.openclip.OpenClip::Item-0"
        let next = MenuBarPositionSync.rehomeIconsWithoutARealSlot(
            [arrow: 405, "status:com.example.kept::Item-0": 408, fresh: 7.5])
        XCTAssertEqual(next[fresh], 418)
        XCTAssertEqual(next["status:com.example.kept::Item-0"], 408)
    }

    func test_pointIsOverMenuBar_onlyTheTopStrip() {
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertTrue(MenuBarPositionSync.pointIsOverMenuBar(
            CGPoint(x: 100, y: 10), displayBounds: [display]))
        XCTAssertFalse(MenuBarPositionSync.pointIsOverMenuBar(
            CGPoint(x: 100, y: 400), displayBounds: [display]))
        XCTAssertFalse(MenuBarPositionSync.pointIsOverMenuBar(
            CGPoint(x: 2000, y: 10), displayBounds: [display]))
    }

    func test_storePinnedSlotsFromAgent_copiesOnlyTheIconInThePinnedSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let main = "status:com.peetzweg.opensidecar.mac::Item-0"
        let extra = "status:com.peetzweg.opensidecar.mac::Screen Sharing"
        let store = [arrow: 302.0, separator: 524.0, main: 280.0, extra: 60.0]
        let agent = [arrow: 302.0, separator: 524.0, main: 414.0, extra: 60.9375]
        let next = MenuBarPositionSync.storePinnedSlotsFromAgent(
            store, agent: agent,
            sections: ["com.peetzweg.opensidecar.mac": .visible])
        XCTAssertEqual(next[extra], 60.9375)
        XCTAssertEqual(next[main], 280, "the hidden-band sibling is not a visible slot")
    }

    func test_launchKeepingSavedOrder_leavesExistingSlotsOnTheScreen() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let itsy = "status:com.mowglii.ItsycalApp::ItsycalStatusItem"
        let miwork = "status:com.larksuite.feishu.ka.saxmsa667.mac.helper::Item-0"
        let open = "status:com.peetzweg.opensidecar.mac::Item-0"
        let extra = "status:com.peetzweg.opensidecar.mac::Screen Sharing"
        let store = [arrow: 302.0, separator: 524.0, itsy: 0.0, miwork: 270.0, open: 414.0, extra: 60.9375]
        let agent = [arrow: 302.0, separator: 524.0, itsy: 0.0, miwork: 346.0, open: 414.0, extra: 60.9375]
        let result = MenuBarPositionSync.launchKeepingSavedOrder(
            store: store, agent: agent,
            sections: [
                "com.mowglii.ItsycalApp": .visible,
                "com.larksuite.feishu.ka.saxmsa667.mac.helper": .visible,
                "com.peetzweg.opensidecar.mac": .visible,
            ])
        XCTAssertEqual(result.agent[itsy], 0)
        XCTAssertEqual(result.store[itsy], 0)
        XCTAssertEqual(result.agent[miwork], 270)
        XCTAssertEqual(result.store[miwork], 270)
        XCTAssertEqual(result.agent[open], 414)
        XCTAssertEqual(result.store[open], 414)
        XCTAssertEqual(result.agent[extra], 60.9375)
        XCTAssertEqual(result.agent[arrow], 302)
        XCTAssertEqual(result.store[arrow], 302)
        XCTAssertEqual(result.agent[separator], 524)
        let updates = MenuBarPositionSync.agentUpdatesForUnsavedKeys(
            desired: result.agent, current: agent, saved: store)
        XCTAssertTrue(updates.isEmpty)
        let restore = MenuBarPositionSync.savedSlotsToRestore(store: result.store, agent: agent)
        XCTAssertEqual(restore[miwork], 270)
        XCTAssertNil(restore[itsy])
        XCTAssertNil(restore[open])
        XCTAssertNil(restore[arrow])
    }

    func test_launchKeepingSavedOrder_placesOnlyTheUnsavedIcon() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let known = "status:com.tencent.xinWeChat::Item-0"
        let fresh = "status:com.example.new::Item-0"
        let store = [arrow: 302.0, separator: 524.0, known: 250.0]
        let agent = [arrow: 340.0, separator: 524.0, known: 288.0, fresh: 900.0]
        let result = MenuBarPositionSync.launchKeepingSavedOrder(
            store: store, agent: agent, sections: ["com.tencent.xinWeChat": .visible])
        XCTAssertEqual(result.agent[known], 250)
        XCTAssertEqual(result.store[known], 250)
        XCTAssertEqual(result.agent[arrow], 302)
        XCTAssertEqual(result.agent[fresh], 312)
        XCTAssertEqual(result.store[fresh], 312)
        let updates = MenuBarPositionSync.agentUpdatesForUnsavedKeys(
            desired: result.agent, current: agent, saved: store)
        XCTAssertEqual(Set(updates.keys), [fresh])
        XCTAssertEqual(updates[fresh], 312)
        let restore = MenuBarPositionSync.savedSlotsToRestore(store: result.store, agent: agent)
        XCTAssertEqual(restore[known], 250)
        XCTAssertEqual(restore[arrow], 302)
        XCTAssertEqual(restore[fresh], 312)
    }

    func test_hiddenPinSlotsOnTheVisibleSide_movesSurgePastTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let miwork = "status:com.larksuite.feishu.ka.saxmsa667.mac.helper::Item-0"
        let downie = "status:com.charliemonroe.Downie-setapp::Item-0"
        let monocle = "status:dk.heyiam.monocle::Item-0"
        let open = "status:com.peetzweg.opensidecar.mac::Item-0"
        let positions = [
            arrow: 317.0, separator: 467.0,
            miwork: 270.0, downie: 279.0, surge: 281.0, open: 286.0, wechat: 308.0,
            monocle: 319.0,
        ]
        let moved = MenuBarPositionSync.hiddenPinSlotsOnTheVisibleSide(
            positions: positions,
            sections: [
                "com.nssurge.surge-mac": .hidden,
                "com.tencent.xinWeChat": .hidden,
                "com.larksuite.feishu.ka.saxmsa667.mac.helper": .hidden,
                "com.charliemonroe.Downie-setapp": .visible,
                "dk.heyiam.monocle": .hidden,
                "com.peetzweg.opensidecar.mac": .visible,
            ])
        XCTAssertEqual(Set(moved.keys), [surge, wechat, miwork])
        XCTAssertGreaterThan(moved[surge] ?? 0, 317)
        XCTAssertLessThan(moved[surge] ?? 999, 467)
        XCTAssertLessThan(moved[miwork] ?? 999, moved[surge] ?? 0)
        XCTAssertLessThan(moved[surge] ?? 999, moved[wechat] ?? 0)
        XCTAssertNil(moved[downie])
        XCTAssertNil(moved[open])
        XCTAssertNil(moved[monocle])
        XCTAssertNil(moved[arrow])
    }

    func test_slotsOutsideTheirSection_movesOnlyIconsOutsideTheirSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let miwork = "status:com.larksuite.feishu.ka.saxmsa667.mac.helper::Item-0"
        let downie = "status:com.charliemonroe.Downie-setapp::Item-0"
        let monocle = "status:dk.heyiam.monocle::Item-0"
        let open = "status:com.peetzweg.opensidecar.mac::Item-0"
        let paper = "status:com.w.paper::pap.er.status-item"
        let paperMain = "status:com.w.paper::com.w.paper.status-item"
        let stray = "status:com.example.visible::Item-0"
        let tucked = "status:com.example.always::Item-0"
        let stacked = "status:com.example.stacked::Item-0"
        let stackedPeer = "status:com.example.stackedpeer::Item-0"
        let positions = [
            arrow: 317.0, separator: 467.0,
            miwork: 270.0, downie: 279.0, surge: 281.0, open: 286.0, wechat: 308.0,
            monocle: 319.0, paper: 528.0, paperMain: 452.0,
            stray: 400.0, tucked: 200.0, stacked: 60.9375, stackedPeer: 60.9375,
        ]
        let moved = MenuBarPositionSync.slotsOutsideTheirSection(
            positions: positions,
            sections: [
                "com.nssurge.surge-mac": .hidden,
                "com.tencent.xinWeChat": .hidden,
                "com.larksuite.feishu.ka.saxmsa667.mac.helper": .hidden,
                "com.charliemonroe.Downie-setapp": .visible,
                "dk.heyiam.monocle": .hidden,
                "com.peetzweg.opensidecar.mac": .visible,
                "com.w.paper": .hidden,
                "com.example.visible": .visible,
                "com.example.always": .alwaysHidden,
                "com.example.stacked": .hidden,
                "com.example.stackedpeer": .visible,
            ])
        XCTAssertEqual(Set(moved.keys), [surge, wechat, miwork, paper, stray, tucked])
        XCTAssertGreaterThan(moved[surge] ?? 0, 317)
        XCTAssertLessThan(moved[surge] ?? 999, 467)
        XCTAssertLessThan(moved[miwork] ?? 999, moved[surge] ?? 0)
        XCTAssertLessThan(moved[surge] ?? 999, moved[wechat] ?? 0)
        XCTAssertGreaterThan(moved[paper] ?? 0, 317)
        XCTAssertLessThan(moved[paper] ?? 999, 467)
        XCTAssertLessThan(moved[stray] ?? 999, 317)
        XCTAssertGreaterThan(moved[tucked] ?? 0, 467)
        XCTAssertNil(moved[downie])
        XCTAssertNil(moved[open])
        XCTAssertNil(moved[monocle])
        XCTAssertNil(moved[paperMain])
        XCTAssertNil(moved[stacked])
        XCTAssertNil(moved[stackedPeer])
        XCTAssertNil(moved[arrow])
        XCTAssertNil(moved[separator])
    }

    func test_repairIconsSharingOneCollapsedSlot_spreadsVisiblePile() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let a = "status:com.example.a::Item-0"
        let b = "status:com.example.b::Item-0"
        let c = "status:com.example.c::Item-0"
        let positions = [
            arrow: 300.0, separator: 500.0,
            a: 60.9375, b: 60.9375, c: 60.9375,
        ]
        let moved = MenuBarPositionSync.repairIconsSharingOneCollapsedSlot(
            positions: positions,
            sections: [
                "com.example.a": .visible,
                "com.example.b": .visible,
                "com.example.c": .visible,
            ])
        XCTAssertEqual(Set(moved.keys), [a, b, c])
        XCTAssertTrue(moved.values.allSatisfy { $0 < 300 })
        XCTAssertEqual(Set(moved.values).count, 3)
    }

    func test_slotsOutsideTheirSection_movesKlackLeftOfArrowIntoHiddenBand() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let klack = "status:com.henrikruscon.Klack::Klack"
        let andfiles = "status:com.catchingnow.andfiles::Item-0"
        let moved = MenuBarPositionSync.slotsOutsideTheirSection(
            positions: [arrow: 277, separator: 457, klack: 273, andfiles: 279.88],
            sections: [
                "com.henrikruscon.Klack": .hidden,
                "com.catchingnow.andfiles": .hidden,
            ])
        XCTAssertEqual(Set(moved.keys), [klack])
        XCTAssertGreaterThan(moved[klack] ?? 0, 277)
        XCTAssertLessThan(moved[klack] ?? 999, 457)
    }

    func test_slotsOutsideTheirSection_leavesIconsAlreadyInTheirSection() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let downie = "status:com.charliemonroe.Downie-setapp::Item-0"
        let fancy = "status:li.chih.mac.fancytool::FancyTool_Hidder_Main"
        let moved = MenuBarPositionSync.slotsOutsideTheirSection(
            positions: [arrow: 317, separator: 467, surge: 340, downie: 279, fancy: 500],
            sections: [
                "com.nssurge.surge-mac": .hidden,
                "com.charliemonroe.Downie-setapp": .visible,
                "li.chih.mac.fancytool": .alwaysHidden,
            ])
        XCTAssertTrue(moved.isEmpty)
    }

    func test_storeAfterControlMove_keepsOtherIconsAndTheirSections() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let downie = "status:com.charliemonroe.Downie-setapp::Item-0"
        let open = "status:com.peetzweg.opensidecar.mac::Item-0"
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let store = [arrow: 317.0, separator: 467.0, downie: 279.0, open: 286.0, surge: 324.0]
        let agent = [arrow: 280.0, separator: 467.0, downie: 279.0, open: 400.0, surge: 410.0]
        let next = MenuBarPositionSync.storeAfterControlMove(
            store: store, agent: agent, movedControls: [arrow],
            sections: [
                "com.charliemonroe.Downie-setapp": .visible,
                "com.peetzweg.opensidecar.mac": .visible,
                "com.nssurge.surge-mac": .hidden,
            ])
        XCTAssertEqual(next[arrow], 280)
        XCTAssertEqual(next[separator], 467)
        XCTAssertEqual(next[downie], 279)
        XCTAssertEqual(next[surge], 324, "a hidden icon still inside its section keeps its slot")
        XCTAssertLessThan(next[open] ?? 999, 280, "a visible icon left past the new arrow returns to the visible side")
        XCTAssertNotEqual(next[open], 400, "the other icon does not take MenuBarAgent's drifted slot")
    }

    func test_sectionUpdatesAfterIconDrag_usesTheDraggedIconNotTheSibling() {
        let arrow = MenuBarPositionSync.arrowKey
        let main = "status:com.peetzweg.opensidecar.mac::Item-0"
        let extra = "status:com.peetzweg.opensidecar.mac::Screen Sharing"
        let agent = [arrow: 317.0, main: 286.0, extra: 340.0]
        let updates = MenuBarPositionSync.sectionUpdatesAfterIconDrag(
            positions: agent, adopted: [extra],
            sections: ["com.peetzweg.opensidecar.mac": .visible], ignoringDrags: [])
        XCTAssertEqual(updates.map(\.bundle), ["com.peetzweg.opensidecar.mac"])
        XCTAssertEqual(updates.first?.section, .hidden)
    }

    func test_savedSlotsOfUndraggedIcons_skipsTheDraggedIcon() {
        let arrow = MenuBarPositionSync.arrowKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 317.0, surge: 324.0, wechat: 329.0]
        let agent = [arrow: 330.0, surge: 351.0, wechat: 399.0]
        let updates = MenuBarPositionSync.savedSlotsOfUndraggedIcons(
            store: store, agent: agent, except: [surge])
        XCTAssertEqual(updates[wechat], 329)
        XCTAssertNil(updates[surge])
        XCTAssertEqual(updates[arrow], 317, "an icon drag puts the arrow back")
    }

    func test_hiddenPinSlotsOnTheVisibleSide_leavesAHiddenPinAlreadyPastTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let moved = MenuBarPositionSync.hiddenPinSlotsOnTheVisibleSide(
            positions: [arrow: 317, separator: 467, surge: 340],
            sections: ["com.nssurge.surge-mac": .hidden])
        XCTAssertTrue(moved.isEmpty)
    }

    func test_launchKeepingSavedOrder_doesNotMoveTheArrowOrAnAlwaysHiddenSlot() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let surge = "status:com.nssurge.surge-mac::Item-0"
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let fancy = "status:li.chih.mac.fancytool::FancyTool_Hidder_Main"
        let store = [arrow: 343.0, separator: 522.0, surge: 339.0, wechat: 305.0, fancy: 321.734375]
        let result = MenuBarPositionSync.launchKeepingSavedOrder(
            store: store, agent: store,
            sections: [
                "com.nssurge.surge-mac": .hidden,
                "com.tencent.xinWeChat": .visible,
                "li.chih.mac.fancytool": .alwaysHidden,
            ])
        XCTAssertEqual(result.agent[arrow], 343)
        XCTAssertEqual(result.store[arrow], 343)
        XCTAssertEqual(result.agent[surge], 339)
        XCTAssertEqual(result.agent[wechat], 305)
        XCTAssertEqual(result.agent[fancy], 321.734375)
        XCTAssertEqual(result.agent[separator], 522)
    }

    func test_launch_visiblePinPullsTheHiddenSiblingBackBesideTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let main = "status:com.peetzweg.opensidecar.mac::Item-0"
        let extra = "status:com.peetzweg.opensidecar.mac::Screen Sharing"
        let rawAgent = [arrow: 302.0, separator: 524.0, main: 414.0, extra: 60.9375]
        let result = MenuBarPositionSync.launchHonoringMenuBarAgent(
            store: rawAgent, agent: rawAgent,
            sections: ["com.peetzweg.opensidecar.mac": .visible])
        XCTAssertLessThan(result.agent[main] ?? 302, 302)
        XCTAssertEqual(result.agent[extra], 60.9375)
        let saved = MenuBarPositionSync.storePinnedSlotsFromAgent(
            result.store, agent: rawAgent,
            sections: ["com.peetzweg.opensidecar.mac": .visible])
        XCTAssertEqual(saved[main], result.store[main])
        XCTAssertLessThan(saved[main] ?? 302, 302)
    }

    func test_rehomeIconsWithoutARealSlot_keepsADraggedZeroSlot() {
        let arrow = MenuBarPositionSync.arrowKey
        let itsy = "status:com.mowglii.ItsycalApp::ItsycalStatusItem"
        let next = MenuBarPositionSync.rehomeIconsWithoutARealSlot(
            [arrow: 340, "status:com.example.kept::Item-0": 308, itsy: 0],
            sections: ["com.mowglii.ItsycalApp": .visible])
        XCTAssertEqual(next[itsy], 0)
        XCTAssertEqual(next["status:com.example.kept::Item-0"], 308)
    }

    func test_rehomeIconsWithoutARealSlot_firstAppearanceAtZeroGoesBesideTheArrow() {
        let arrow = MenuBarPositionSync.arrowKey
        let fresh = "status:com.example.new::Item-0"
        let next = MenuBarPositionSync.rehomeIconsWithoutARealSlot([arrow: 340, fresh: 0])
        XCTAssertEqual(next[fresh], 350)
    }

    func test_rehomeIconsWithoutARealSlot_keepsAVisiblePinOnTheClockSide() {
        let arrow = MenuBarPositionSync.arrowKey
        let itsy = "status:com.mowglii.ItsycalApp::ItsycalStatusItem"
        let next = MenuBarPositionSync.rehomeIconsWithoutARealSlot(
            [arrow: 340, "status:com.example.kept::Item-0": 300, itsy: 7.5],
            sections: ["com.mowglii.ItsycalApp": .visible])
        XCTAssertEqual(next[itsy], 320)
        XCTAssertLessThan(next[itsy] ?? 340, 340)
        XCTAssertEqual(next["status:com.example.kept::Item-0"], 300)
    }

    func test_fromPinsAndAgent_buildsSectionsWithoutAccessibility() {
        let arrow = MenuBarPositionSync.arrowKey
        let positions = [arrow: 300.0, "status:com.visible::Item-0": 250.0, "status:com.hidden::Item-0": 350.0]
        let pins = ["com.visible": MenuBarSection.visible, "com.hidden": MenuBarSection.hidden]
        let layout = MenuBarLayout.fromPinsAndAgent(positions: positions, pins: pins)
        XCTAssertEqual(layout.sections["com.visible"], .visible)
        XCTAssertEqual(layout.sections["com.hidden"], .hidden)
    }

    func test_pruneColdStore_dropsAbsentUnpinnedIcons() {
        let arrow = MenuBarPositionSync.arrowKey
        let gone = "status:com.gone::Item-0"
        let store = [arrow: 300.0, gone: 280.0]
        let agent = [arrow: 300.0]
        let pruned = MenuBarPositionSync.pruneColdStore(store, agent: agent, pinnedBundles: [])
        XCTAssertNil(pruned[gone])
        XCTAssertEqual(pruned[arrow], 300)
        let kept = MenuBarPositionSync.pruneColdStore(store, agent: agent, pinnedBundles: ["com.gone"])
        XCTAssertEqual(kept[gone], 280)
    }

    func test_pruneStore_keepsRecentCatalogEntries() {
        let arrow = MenuBarPositionSync.arrowKey
        let key = "status:com.vacation::Item-0"
        let store = [arrow: 300.0, key: 280.0]
        let agent = [arrow: 300.0]
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let seen = ["com.vacation": now.addingTimeInterval(-7 * 24 * 3600)]
        let pruned = MenuBarPositionSync.pruneStore(store, agent: agent, pinnedBundles: [],
                                                    catalogFirstSeen: seen, now: now)
        XCTAssertEqual(pruned[key], 280)
        let stale = MenuBarPositionSync.pruneStore(store, agent: agent, pinnedBundles: [],
                                                   catalogFirstSeen: seen,
                                                   now: now.addingTimeInterval(MenuBarPositionSync.storeRetention + 1))
        XCTAssertNil(stale[key])
    }

    func test_writeAgentUpdates_mergesOnlyChangedKeys() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("com.apple.MenuBar.plist")
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        try Self.writePositions([arrow: 395, wechat: 341], to: url)
        MenuBarAgentWriteGuard.resetIgnoreDeadlineForTests()
        try MenuBarTrailingPositions.writeAgentUpdates([wechat: 340], to: url)
        let reread = try XCTUnwrap(MenuBarTrailingPositions.load(from: url))
        XCTAssertEqual(reread.values[wechat], 340)
        XCTAssertEqual(reread.values[arrow], 395)
    }

    func test_updatesAfterBoundaryMove_usesAgentNumbersWithoutInventory() {
        let updates = PinnedDragApply.updatesAfterBoundaryMove(
            items: [],
            arrow: CGRect(x: 100, y: 0, width: 1, height: 22),
            alwaysHidden: nil,
            isLTR: true,
            excluding: "com.dwarvesv.minimalbar",
            currentSection: { _ in .visible },
            ignoringDrags: [],
            positions: ["com.hidden": 400, "com.visible": 200],
            arrowPosition: 300,
            separatorPosition: nil)
        XCTAssertEqual(updates.map(\.bundle), ["com.hidden"])
        XCTAssertEqual(updates.first?.section, .hidden)
    }

    func test_agentFingerprint_isStableForSameTable() {
        let table = [MenuBarPositionSync.arrowKey: 100.0, "status:com.a::Item-0": 200.0]
        XCTAssertEqual(MenuBarPositionSync.agentFingerprint(table),
                       MenuBarPositionSync.agentFingerprint(table))
        XCTAssertEqual(MenuBarPositionSync.agentFingerprint(table),
                       MenuBarPositionSync.agentFingerprint(table))
    }

    func test_trailingPositionsWrite_skipsIdenticalOnDiskValues() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("com.apple.MenuBar.plist")
        let values = [MenuBarPositionSync.arrowKey: 395.0]
        try Self.writePositions(values, to: url)
        MenuBarAgentWriteGuard.resetIgnoreDeadlineForTests()
        try MenuBarTrailingPositions(values: values).write(to: url)
        let reread = try XCTUnwrap(MenuBarTrailingPositions.load(from: url))
        XCTAssertEqual(reread.values, values)
    }

    func test_needsPull_whenStoreAndAgentAgree() {
        let arrow = MenuBarPositionSync.arrowKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let store = [arrow: 395.0, wechat: 341.0]
        let agent = [arrow: 395.0, wechat: 341.0]
        XCTAssertFalse(MenuBarPositionSync.needsPull(store: store, agent: agent))
        let fresh = "status:com.example.fresh::Item-0"
        XCTAssertTrue(MenuBarPositionSync.needsPull(store: store, agent: store.merging([fresh: 200]) { _, n in n }))
        XCTAssertTrue(MenuBarPositionSync.needsPull(store: store, agent: [arrow: 395, wechat: 320]))
    }

    func test_writeGuard_ignoresOurOwnMenuBarAgentEcho() {
        MenuBarAgentWriteGuard.resetIgnoreDeadlineForTests()
        let now = Date().timeIntervalSinceReferenceDate
        XCTAssertFalse(MenuBarAgentWriteGuard.ignoresFileEvent(now: now))
        MenuBarAgentWriteGuard.noteHiddenBarWroteMenuBarAgent(now: now)
        XCTAssertTrue(MenuBarAgentWriteGuard.ignoresFileEvent(now: now + 0.1))
        XCTAssertFalse(MenuBarAgentWriteGuard.ignoresFileEvent(now: now + 0.4))
    }

    func test_watch_pullsWhenThePlistFileChanges() throws {
        AppDefaults.sideEffectsOptIn = true
        defer { AppDefaults.sideEffectsOptIn = false }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("com.apple.MenuBar.plist")
        let arrow = MenuBarPositionSync.arrowKey
        let known = "status:com.example.known::Item-0"
        let fresh = "status:com.example.fresh::Item-0"
        try Self.writePositions([arrow: 395, known: 341], to: url)
        UserDefaultsMenuBarPositions().values = [arrow: 395, known: 341]

        let placed = expectation(description: "plist change pulls")
        placed.assertForOverFulfill = false
        let watch = MenuBarPositionWatch(url: url) { placed.fulfill() }
        let next = dir.appendingPathComponent("next.plist")
        try Self.writePositions([arrow: 395, known: 341, fresh: 200], to: next)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: next)

        wait(for: [placed], timeout: 2)
        let freshKey = fresh
        let slot = UserDefaultsMenuBarPositions().values[freshKey]
        XCTAssertEqual(slot, 405, "new icon slotted in hidden band beside the arrow")
        _ = watch
    }

    private static func writePositions(_ values: [String: Double], to url: URL) throws {
        let root: [String: Any] = ["TrailingItemPreferredPositions": values]
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        try data.write(to: url)
    }

    func test_pull_keepsAMissingIconInTheStoreWithoutWritingItBack() {
        let arrow = MenuBarPositionSync.arrowKey
        let gone = "status:com.example.gone::Item-0"
        let result = MenuBarPositionSync.pull(
            store: [arrow: 395, gone: 200],
            agent: [arrow: 395])
        XCTAssertEqual(result.store[gone], 200)
        XCTAssertNil(result.agent[gone])
    }

    func test_trailingPositions_roundTripKeepsTheOtherRootKeys() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("menubar-\(UUID().uuidString).plist")
        let root: [String: Any] = [
            "TrailingItemPreferredPositions": ["module:Clock": 0],
            "Other": "keep",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try MenuBarTrailingPositions(values: ["module:Clock": 12]).write(to: url)
        XCTAssertEqual(MenuBarTrailingPositions.load(from: url)?.values["module:Clock"], 12)
        let again = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        XCTAssertEqual(again?["Other"] as? String, "keep")
    }

    /// MenuBarAgent reads this table through cfprefsd. A direct file write leaves
    /// that cache on the old number, so the launch sync has to publish into it.
    func test_write_reachesThePreferencesCacheMenuBarAgentReads() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("menubar-cache-\(UUID().uuidString).plist")
        let domain = url.path as CFString
        let key = "TrailingItemPreferredPositions" as CFString
        defer {
            CFPreferencesSetAppValue(key, nil, domain)
            CFPreferencesAppSynchronize(domain)
            try? FileManager.default.removeItem(at: url)
        }
        CFPreferencesSetAppValue(key, ["module:Clock": NSNumber(value: 1)] as CFDictionary, domain)
        XCTAssertTrue(CFPreferencesAppSynchronize(domain))

        try MenuBarTrailingPositions(values: ["module:Clock": 12]).write(to: url)

        let cached = CFPreferencesCopyAppValue(key, domain) as? [String: Any]
        XCTAssertEqual((cached?["module:Clock"] as? NSNumber)?.intValue, 12)
    }

    /// Launch must merge against the cache. The file can be older than the
    /// numbers MenuBarAgent is using.
    func test_loadAgent_prefersThePreferencesCacheOverAStaleFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("menubar-stale-\(UUID().uuidString).plist")
        let domain = url.path as CFString
        let key = "TrailingItemPreferredPositions" as CFString
        defer {
            CFPreferencesSetAppValue(key, nil, domain)
            CFPreferencesAppSynchronize(domain)
            try? FileManager.default.removeItem(at: url)
        }
        CFPreferencesSetAppValue(key, ["module:Clock": NSNumber(value: 12)] as CFDictionary, domain)
        let stale: [String: Any] = ["TrailingItemPreferredPositions": ["module:Clock": 1]]
        let data = try PropertyListSerialization.data(fromPropertyList: stale, format: .binary, options: 0)
        try data.write(to: url)

        let cached = CFPreferencesCopyAppValue(key, domain) as? [String: Any]
        XCTAssertEqual((cached?["module:Clock"] as? NSNumber)?.intValue, 12)
        XCTAssertEqual(MenuBarTrailingPositions.load(from: url)?.values["module:Clock"], 1)
        XCTAssertEqual(MenuBarTrailingPositions.loadAgent(from: url)?.values["module:Clock"], 12)
    }

    func test_applyMirrorFromAgent_controlDragRestoresSavedSlotsAndReSlotsNewIcons() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let wechat = "status:com.tencent.xinWeChat::Item-0"
        let fresh = "status:com.example.fresh::Item-0"
        AppDefaults.sideEffectsOptIn = true
        defer { AppDefaults.sideEffectsOptIn = false }
        let defaults = AppDefaults.store
        let prior = defaults.dictionary(forKey: UserDefaultsMenuBarPositions.key)
        let store = [arrow: 343.0, separator: 570.0, wechat: 339.0]
        UserDefaultsMenuBarPositions().values = store
        defer {
            if let prior { defaults.set(prior, forKey: UserDefaultsMenuBarPositions.key) }
            else { defaults.removeObject(forKey: UserDefaultsMenuBarPositions.key) }
        }
        // The separator moves (a control drag); MenuBarAgent pushed wechat
        // past the boundary and parked a brand-new icon on a huge number.
        // preferredDragBundle is cleared so the app-host drag monitor does not
        // name a bundle between the two calls (a control drag names none).
        MenuBarPositionSync.setPreferredDragBundle(nil)
        MenuBarPositionSync.beginDragSession(agent: store)
        MenuBarPositionSync.setPreferredDragBundle(nil)
        let agent = [arrow: 343.0, separator: 600.0, wechat: 640.0, fresh: 49600.0]
        let (_, changed) = MenuBarPositionSync.applyMirrorFromAgent(agent: agent)
        let saved = UserDefaultsMenuBarPositions().values
        XCTAssertTrue(changed, "the restored row changed")
        XCTAssertEqual(saved[arrow], 343.0)
        XCTAssertEqual(saved[separator], 600.0, "the control drop is the drop")
        XCTAssertEqual(saved[wechat], 339.0, "the pushed icon returns to its saved slot")
        let freshSlot = saved[fresh]
        XCTAssertNotNil(freshSlot)
        guard let freshSlot else { return }
        XCTAssertGreaterThan(freshSlot, 343.0, "the new icon sits past the arrow")
        XCTAssertLessThan(freshSlot, 600.0, "and inside the hidden band, not parked at 49600")
        MenuBarPositionSync.endDragSession()
    }

    func test_applyMirrorFromAgent_newIconSlottedWhenNoControlMoved() {
        let arrow = MenuBarPositionSync.arrowKey
        let separator = MenuBarPositionSync.separatorKey
        let fresh = "status:com.example.fresh::Item-0"
        AppDefaults.sideEffectsOptIn = true
        defer { AppDefaults.sideEffectsOptIn = false }
        let defaults = AppDefaults.store
        let prior = defaults.dictionary(forKey: UserDefaultsMenuBarPositions.key)
        let store = [arrow: 343.0, separator: 570.0]
        UserDefaultsMenuBarPositions().values = store
        defer {
            if let prior { defaults.set(prior, forKey: UserDefaultsMenuBarPositions.key) }
            else { defaults.removeObject(forKey: UserDefaultsMenuBarPositions.key) }
        }
        // No control moved: a plain icon drag. The new icon still needs a slot.
        MenuBarPositionSync.beginDragSession(agent: store)
        let agent = [arrow: 343.0, separator: 570.0, fresh: 49600.0]
        let (_, changed) = MenuBarPositionSync.applyMirrorFromAgent(agent: agent)
        let saved = UserDefaultsMenuBarPositions().values
        XCTAssertTrue(changed)
        let freshSlot = saved[fresh]
        XCTAssertNotNil(freshSlot)
        guard let freshSlot else { return }
        XCTAssertLessThan(freshSlot, 570.0, "slotted inside the hidden band")
        XCTAssertGreaterThan(freshSlot, 343.0)
        MenuBarPositionSync.endDragSession()
    }
}
