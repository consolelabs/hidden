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
}
