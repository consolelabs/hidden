import XCTest
@testable import Hidden_Bar

private func makeExtra(appName: String, x: CGFloat, title: String? = nil) -> MenuBarExtraInfo {
    MenuBarExtraInfo(
        element: AXUIElementCreateApplication(0),
        appName: appName,
        appIcon: nil,
        title: title,
        pid: 0,
        position: CGPoint(x: x, y: 0),
        size: CGSize(width: 22, height: 22)
    )
}

// The window that hosts an extra made by makeExtra at `x`.
private func window(x: CGFloat, onScreen: Bool) -> StatusWindow {
    StatusWindow(frame: CGRect(x: x - 8, y: 0, width: 38, height: 33), isOnScreen: onScreen)
}

/// Contract: NotchOverflowController.buildOverflowMenu must render a
/// correct, inspectable NSMenu from fetched extras. NSMenu/NSMenuItem
/// construction runs headlessly (no window needed), so this is unit-testable
/// despite living in an AppKit-heavy controller.
/// Serves: the user browsing the overflow menu to find and reach an icon
/// that macOS silently dropped behind the notch.
/// Behaviors covered (10): empty state when nothing is found, the header
/// counts only the extras behind the notch and shows zero when there are
/// none, a visible extra is not listed (it can be clicked where it is), the
/// header renders at full-contrast label color, an extra with an empty title
/// falls back to the app name, a listed extra is a plain row with no warning
/// mark, an extra Hidden Bar parked itself is not listed, an extra macOS left
/// out right of the boundary is listed, and when no extra is drawn at all
/// (the menu bar is not showing) the boundary decides instead.
/// Mock boundary: extras, boundary, status windows and display frames are
/// injected directly, bypassing the live AXUIElement enumeration
/// (getAllMenuBarExtras) and the live window list. Injecting extras alone
/// leaves the windows empty, so the boundary decides.
final class NotchOverflowMenuBuilderTests: XCTestCase {

    func test_panelCandidatesIncludeParkedOnlyWhileCollapsedAndKeepVisualOrder() {
        let parked = makeExtra(appName: "Parked", x: -3000)
        let notch = makeExtra(appName: "Notch", x: 700)
        let visible = makeExtra(appName: "Visible", x: 1100)
        let windows = [window(x: -3000, onScreen: false), window(x: 700, onScreen: false),
                       window(x: 1100, onScreen: true)]
        let displays = [CGRect(x: 0, y: 0, width: 1512, height: 982)]
        let collapsed = MenuBarExtraClassifier.panelCandidates(
            [visible, notch, parked], boundary: 848, windows: windows,
            displays: displays, separatorCollapsed: true)
        XCTAssertEqual(collapsed.map { $0.item.appName }, ["Parked", "Notch"])
        XCTAssertEqual(collapsed.map { $0.state }, [.parked, .behindNotch])
        let expanded = MenuBarExtraClassifier.panelCandidates(
            [visible, notch, parked], boundary: 848, windows: windows,
            displays: displays, separatorCollapsed: false)
        XCTAssertEqual(expanded.map { $0.item.appName }, ["Notch"])
    }

    // Given the copy macOS 26 made of every window, not drawn, at the same place or a point away
    // When listing what does not fit
    // Then a drawn item is not listed, whichever window comes first, and a left-out one is
    func test_copyOfADrawnWindowDoesNotMakeItsItemLeftOut() {
        let displays = [CGRect(x: 0, y: 0, width: 1512, height: 982)]
        let items = [makeExtra(appName: "Notch", x: 700), makeExtra(appName: "Wi-Fi", x: 1100), makeExtra(appName: "Battery", x: 1200)]
        let windows = [window(x: 700, onScreen: false), window(x: 1100, onScreen: false), window(x: 1100, onScreen: true),
                       window(x: 1200, onScreen: false), window(x: 1201, onScreen: true)]
        for windows in [windows, windows.reversed()] {
            let listed = MenuBarExtraClassifier.panelCandidates(items, boundary: nil, windows: windows,
                                                                displays: displays, separatorCollapsed: false)
            XCTAssertEqual(listed.map { $0.item.appName }, ["Notch"])
            XCTAssertEqual(MenuBarExtraClassifier.classify(items, boundary: 848, windows: windows, displays: displays)
                .hidden.map(\.appName), ["Notch"])
        }
    }

    // Given an item macOS left out whose app still reports where it was parked
    // When asking whether the row would be short
    // Then it is, until the app reports the place its window has
    func test_lateAppIsMissingUntilItReportsItsWindow() {
        let displays = [CGRect(x: 0, y: 0, width: 1512, height: 982)]
        let windows = [window(x: 700, onScreen: false), window(x: 1100, onScreen: true)]
        let visible = makeExtra(appName: "Visible", x: 1100)
        XCTAssertTrue(MenuBarExtraClassifier.isMissingItems(
            [makeExtra(appName: "Late", x: -3000), visible], windows: windows, displays: displays))
        XCTAssertFalse(MenuBarExtraClassifier.isMissingItems(
            [makeExtra(appName: "Late", x: 700), visible], windows: windows, displays: displays))
    }

    func test_panelCandidatesFailClosedWhenDisplayOrWholeBarIsUnavailable() {
        let items = [makeExtra(appName: "Notch", x: 700), makeExtra(appName: "Visible", x: 1100)]
        let windows = [window(x: 700, onScreen: false), window(x: 1100, onScreen: false)]
        XCTAssertTrue(MenuBarExtraClassifier.panelCandidates(
            items, boundary: 848, windows: windows, displays: [], separatorCollapsed: true).isEmpty)
        XCTAssertTrue(MenuBarExtraClassifier.panelCandidates(
            items, boundary: 848, windows: windows,
            displays: [CGRect(x: 0, y: 0, width: 1512, height: 982)], separatorCollapsed: true).isEmpty)
        XCTAssertTrue(MenuBarExtraClassifier.panelCandidates(
            items, boundary: 848, windows: [],
            displays: [CGRect(x: 0, y: 0, width: 1512, height: 982)], separatorCollapsed: true).isEmpty)
    }

    func test_panelCandidatesRequireOnscreenWindowEvidenceRatherThanBoundaryFallback() {
        let parked = makeExtra(appName: "Parked", x: -3000)
        // There is no host window for this item. With no boundary, the state
        // fallback calls it visible even though no supplied window is onscreen.
        let unmatched = makeExtra(appName: "Unmatched", x: 1100)
        let result = MenuBarExtraClassifier.panelCandidates(
            [parked, unmatched], boundary: nil,
            windows: [window(x: -3000, onScreen: false)],
            displays: [CGRect(x: 0, y: 0, width: 1512, height: 982)],
            separatorCollapsed: true)
        XCTAssertTrue(result.isEmpty)
    }

    func test_accessibilityPromptIsRequestedOnlyOnceAndTrustIsRechecked() {
        let subject = NotchOverflowController()
        var trusted = false
        var prompts = 0
        let check = { subject.ensureAccessibility(once: true, isTrusted: { trusted }, prompt: { prompts += 1 }) }
        XCTAssertFalse(check())
        XCTAssertFalse(check())
        XCTAssertEqual(prompts, 1)
        // The user's own "Show Notch Items" still asks every time.
        XCTAssertFalse(subject.ensureAccessibility(isTrusted: { trusted }, prompt: { prompts += 1 }))
        XCTAssertEqual(prompts, 2)
        trusted = true
        XCTAssertTrue(check())
        XCTAssertEqual(prompts, 2)
    }

    func test_activationTargetsSelectedElementAndReportsActionFailure() {
        var pressed: [Int] = []
        let result = MenuBarExtraActivator.activate(
            element: 2, action: "press", children: { _ in .available([]) },
            actions: { _ in .available(["press"]) },
            perform: { element, _ in pressed.append(element); return .cannotComplete }
        )
        XCTAssertEqual(pressed, [2], "do not select another item belonging to the same app")
        XCTAssertEqual(result, .failed(.cannotComplete))
    }

    func test_activationFindsChildAndDoesNotSubstituteLeftClickForContextMenu() {
        var pressed: [Int] = []
        let result = MenuBarExtraActivator.activate(
            element: 1, action: "showMenu", children: { _ in .available([2]) },
            actions: { $0 == 1 ? .available(["press"]) : .available(["showMenu"]) },
            perform: { element, _ in pressed.append(element); return .success }
        )
        XCTAssertEqual(pressed, [2])
        XCTAssertEqual(result, .accepted)
        let unsupported = MenuBarExtraActivator.activate(
            element: 1, action: "showMenu", children: { _ in .available([]) },
            actions: { _ in .available(["press"]) }, perform: { _, _ in XCTFail("must not press"); return .success }
        )
        XCTAssertEqual(unsupported, .unsupported)
    }

    func test_activationFindsChildAfterParentActionReadFailure() {
        let result = MenuBarExtraActivator.activate(
            element: 1, action: "press", children: { _ in .available([2]) },
            actions: { $0 == 1 ? .failed(.cannotComplete) : .available(["press"]) },
            perform: { element, _ in XCTAssertEqual(element, 2); return .success }
        )
        XCTAssertEqual(result, .accepted)
    }

    func test_activationReportsFailedChildrenReadInsteadOfUnsupported() {
        let result = MenuBarExtraActivator.activate(
            element: 1, action: "press", children: { _ in .failed(.cannotComplete) },
            actions: { _ in .available([]) }, perform: { _, _ in XCTFail("must not press"); return .success }
        )
        XCTAssertEqual(result, .failed(.cannotComplete))
    }

    func test_activationReportsActionReadFailureWhenNoChildSucceeds() {
        let result = MenuBarExtraActivator.activate(
            element: 1, action: "press", children: { _ in .available([2]) },
            actions: { $0 == 1 ? .failed(.cannotComplete) : .available([]) },
            perform: { _, _ in XCTFail("must not press"); return .success }
        )
        XCTAssertEqual(result, .failed(.cannotComplete))
    }

    // Given a press that timed out
    // When the app put up a window meanwhile, or did not
    // Then the first opened its menu and the second failed; any other result stands
    func test_timedOutPressCountsAsOpenedOnlyWithANewWindow() {
        var looks = 0, waits = 0
        let opened = MenuBarExtraActivator.confirm(.failed(.cannotComplete), opened: { looks += 1; return looks == 3 },
                                                   wait: { waits += 1 })
        XCTAssertEqual(opened, .accepted)
        XCTAssertEqual(waits, 2)
        XCTAssertEqual(MenuBarExtraActivator.confirm(.failed(.cannotComplete), opened: { false }, wait: {}),
                       .failed(.cannotComplete))
        for result in [MenuBarExtraActivationResult.accepted, .unsupported, .failed(.invalidUIElement)] {
            XCTAssertEqual(MenuBarExtraActivator.confirm(result, opened: { XCTFail("must not look"); return true }), result)
        }
    }

    private var controller: NotchOverflowController!
    private let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)

    override func setUp() {
        super.setUp()
        controller = NotchOverflowController()
    }

    private func rows(of menu: NSMenu) -> [NSMenuItem] {
        menu.items.filter { $0.representedObject is MenuBarExtraInfo }
    }

    private func header(of menu: NSMenu) -> NSMenuItem? {
        menu.items.first { $0.title.contains("Hidden Behind Notch") }
    }

    // Given no extras were found
    // When building the overflow menu
    // Then it shows a single disabled empty-state item
    func test_noExtrasFound_showsDisabledEmptyStateItem() {
        let menu = controller.buildOverflowMenu(extras: [], boundary: 500)

        let emptyStateItem = menu.items.first { $0.title.contains("No items found") }
        XCTAssertNotNil(emptyStateItem, "an empty result must surface a message explaining why, not a blank menu")
        XCTAssertEqual(emptyStateItem?.isEnabled, false, "the empty-state message is informational, not actionable")
    }

    // Given a mix of hidden and visible extras
    // When building the overflow menu
    // Then the header counts the hidden ones and only they are listed
    func test_mixOfHiddenAndVisibleExtras_listsOnlyTheHiddenOnes() {
        let extras = [
            makeExtra(appName: "Hidden1", x: 100),
            makeExtra(appName: "Hidden2", x: 150),
            makeExtra(appName: "Visible1", x: 900),
        ]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        XCTAssertEqual(header(of: menu)?.title.contains("2"), true, "two hidden extras must be reflected in the header count")
        XCTAssertEqual(rows(of: menu).map(\.title), ["Hidden2", "Hidden1"],
                       "an extra that is drawn can be clicked where it is; listing it here only buries the hidden ones")
    }

    // Given extras were found and none is behind the notch
    // When building the overflow menu
    // Then the header says zero, with no rows and no permission hint
    func test_noExtraBehindNotch_headerShowsZero() {
        let menu = controller.buildOverflowMenu(extras: [makeExtra(appName: "Visible1", x: 900)], boundary: 500)

        XCTAssertEqual(header(of: menu)?.title.contains("0"), true, "the user must see that nothing is hidden, not an empty menu")
        XCTAssertTrue(rows(of: menu).isEmpty)
        XCTAssertNil(menu.items.first { $0.title.contains("No items found") }, "extras were read, so Accessibility is not the problem")
    }

    // Given the header
    // When it's rendered
    // Then it uses full-contrast labelColor, not secondaryLabelColor or
    // AppKit's default dimmed disabled-item style, since the dim style read
    // poorly against a dark selection highlight
    func test_sectionHeaders_useFullContrastLabelColor_notDimmed() {
        let extras = [makeExtra(appName: "HiddenApp", x: 100)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        let color = header(of: menu)?.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.labelColor, "a section header must use the normal full-contrast label color")
    }

    // Given an extra with an empty AX title
    // When building its menu item
    // Then the item falls back to the app's name
    func test_extraWithEmptyTitle_fallsBackToAppName() {
        let extras = [makeExtra(appName: "FallbackApp", x: 100, title: "")]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        XCTAssertEqual(rows(of: menu).first?.title, "FallbackApp", "an empty AX title must fall back to the owning app's name")
    }

    // Given an extra behind the notch
    // When building its menu item
    // Then it is a plain row: every row here is hidden, which the header
    // says, and a warning mark on a row the user is meant to click read as an
    // error
    func test_hiddenExtra_isAPlainRow_withoutWarningMark() {
        let extras = [makeExtra(appName: "HiddenApp", x: 100)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 500)

        let item = rows(of: menu).first
        XCTAssertEqual(item?.title, "HiddenApp")
        XCTAssertNil(item?.attributedTitle, "no warning glyph and no bold weight on a row that works")
    }

    // Given extras Hidden Bar's collapsed separator pushed off the display
    // When building the overflow menu
    // Then they are not listed: the notch did not hide them
    func test_extrasParkedByHiddenBar_areNotListed() {
        let extras = [makeExtra(appName: "Parked", x: -2962), makeExtra(appName: "Clock", x: 1373)]
        let windows = [window(x: -2962, onScreen: false), window(x: 1373, onScreen: true)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 848, windows: windows, displays: [builtIn])

        XCTAssertTrue(rows(of: menu).isEmpty, "an icon Hidden Bar hid itself must not show up as lost behind the notch")
        XCTAssertEqual(header(of: menu)?.title.contains("0"), true)
    }

    // Given an extra right of the safe-area boundary that macOS still left out
    // When building the overflow menu
    // Then it is listed
    func test_extraLeftOutRightOfTheBoundary_isListed() {
        let extras = [makeExtra(appName: "LeftOut", x: 858), makeExtra(appName: "Clock", x: 1373)]
        let windows = [window(x: 858, onScreen: false), window(x: 1373, onScreen: true)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 848, windows: windows, displays: [builtIn])

        XCTAssertEqual(rows(of: menu).map(\.title), ["LeftOut"], "the window server, not the boundary, says what is drawn")
    }

    // Given no extra at all is drawn (a full-screen Space with the menu bar away)
    // When building the overflow menu
    // Then the boundary decides, instead of calling every icon hidden
    func test_noExtraDrawnAtAll_fallsBackToTheBoundary() {
        let extras = [makeExtra(appName: "LeftOfBoundary", x: 700), makeExtra(appName: "Clock", x: 1373)]
        let windows = [window(x: 700, onScreen: false), window(x: 1373, onScreen: false)]

        let menu = controller.buildOverflowMenu(extras: extras, boundary: 848, windows: windows, displays: [builtIn])

        XCTAssertEqual(rows(of: menu).map(\.title), ["LeftOfBoundary"],
                       "with the whole menu bar off screen the window server says nothing about the notch")
    }
}
