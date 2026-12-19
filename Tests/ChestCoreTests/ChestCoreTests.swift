import CoreGraphics
import XCTest
@testable import ChestCore

final class AllowListTests: XCTestCase {
    private func key(_ id: String) -> [String: Any] { ["bundle": ["_0": id]] }

    private func list() -> [Any] {
        [
            key("com.example.a"),
            ["isAllowed": true, "location": key("com.example.a"), "menuItemLocations": [key("com.example.a")]],
            key("com.example.b"),
            ["isAllowed": false, "location": key("com.example.b"),
             "menuItemLocations": [["adhocBinary": ["_0": ["relative": "file:///tmp/B.app/Contents/MacOS/B"]]]]],
        ]
    }

    func testReadsEntries() {
        XCTAssertEqual(AllowList.entries(in: list()), [
            .init(bundleID: "com.example.a", isAllowed: true, itemBundleIDs: ["com.example.a"]),
            .init(bundleID: "com.example.b", isAllowed: false),
        ])
    }

    /// Measured on macOS 27: a helper inside an app's bundle that draws the item gets an
    /// entry keyed by the outer app, listing the helper only as an item location.
    private func helperList() -> [Any] {
        list() + [
            key("com.example.c"),
            ["isAllowed": true, "location": key("com.example.c"), "menuItemLocations": [key("com.example.c.helper")]],
        ]
    }

    func testFindsTheEntryOfAHelperByItsItemLocation() {
        XCTAssertEqual(AllowList.entry(for: "com.example.c.helper", in: helperList())?.bundleID, "com.example.c")
        XCTAssertEqual(AllowList.entry(for: "com.example.c", in: helperList())?.bundleID, "com.example.c")
        XCTAssertEqual(AllowList.entry(for: "com.example.a", in: helperList())?.bundleID, "com.example.a")
        XCTAssertNil(AllowList.entry(for: "com.example.new", in: helperList()))
    }

    func testSwitchesAHelperThroughItsAppsEntry() {
        let result = AllowList.setting(false, for: ["com.example.c.helper", "com.example.new"], in: helperList())
        XCTAssertTrue(result.changed)
        XCTAssertEqual(result.missing, ["com.example.new"])
        let entry = result.list[5] as? [String: Any]
        XCTAssertEqual(entry?["isAllowed"] as? Bool, false)
        XCTAssertEqual(AllowList.itemBundleIDs(of: entry ?? [:]), ["com.example.c.helper"])
        // The other entries are untouched.
        XCTAssertEqual(AllowList.entries(in: result.list).map(\.isAllowed), [true, false, false])
    }

    func testAppAndHelperInOneCall() {
        let result = AllowList.setting(false, for: ["com.example.c", "com.example.c.helper"], in: helperList())
        XCTAssertTrue(result.missing.isEmpty)
        XCTAssertEqual(AllowList.entries(in: result.list).map(\.isAllowed), [true, false, false])
    }

    /// A helper with an entry of its own that is also listed under its app's entry.
    private func doubleList() -> [Any] {
        helperList() + [
            key("com.example.c.helper"),
            ["isAllowed": true, "location": key("com.example.c.helper"), "menuItemLocations": [key("com.example.c.helper")]],
        ]
    }

    func testPrefersAnAppsOwnEntry() {
        XCTAssertEqual(AllowList.entry(for: "com.example.c.helper", in: doubleList())?.bundleID, "com.example.c.helper")
    }

    func testAnAppWithItsOwnEntryIsSwitchedByItAlone() {
        // Another app's entry listing it is left alone, with that app's items.
        let result = AllowList.setting(false, for: ["com.example.c.helper"], in: doubleList())
        XCTAssertEqual(AllowList.entries(in: result.list).map(\.isAllowed), [true, false, true, false])
        XCTAssertEqual(AllowList.isAllowed("com.example.c.helper", in: result.list), false)
        XCTAssertEqual(AllowList.isAllowed("com.example.c", in: result.list), true)
        XCTAssertEqual(AllowList.sharing("com.example.c.helper", in: doubleList()), [])
        XCTAssertEqual(AllowList.sharing("com.example.c", in: doubleList()), [])
    }

    func testAllowedIfAnyOfItsEntriesAllows() {
        // Two apps both list the helper, which has no entry of its own.
        let list = helperList() + [
            key("com.example.d"),
            ["isAllowed": false, "location": key("com.example.d"), "menuItemLocations": [key("com.example.c.helper")]],
        ]
        XCTAssertEqual(AllowList.isAllowed("com.example.c.helper", in: list), true)
        let off = AllowList.setting(false, for: ["com.example.c.helper"], in: list).list
        XCTAssertEqual(AllowList.isAllowed("com.example.c.helper", in: off), false)
        XCTAssertNil(AllowList.isAllowed("com.example.new", in: list))
    }

    func testListingAppsOfHelpers() {
        XCTAssertEqual(AllowList.listingApps(in: helperList()), ["com.example.c.helper": "com.example.c"])
        // A helper with an entry of its own goes by it.
        XCTAssertEqual(AllowList.listingApps(in: doubleList()), [:])
    }

    func testAppsSharingASwitch() {
        XCTAssertEqual(AllowList.sharing("com.example.c.helper", in: helperList()), ["com.example.c"])
        XCTAssertEqual(AllowList.sharing("com.example.c", in: helperList()), ["com.example.c.helper"])
        XCTAssertEqual(AllowList.sharing("com.example.a", in: helperList()), [])
        XCTAssertEqual(AllowList.sharing("com.example.new", in: helperList()), [])
    }

    func testSwitchesOnlyIsAllowedAndKeepsEveryOtherField() {
        let result = AllowList.setting(false, for: ["com.example.a"], in: list())
        XCTAssertTrue(result.changed)
        XCTAssertTrue(result.missing.isEmpty)
        let entry = result.list[1] as? [String: Any]
        XCTAssertEqual(entry?["isAllowed"] as? Bool, false)
        XCTAssertNotNil(entry?["location"])
        XCTAssertNotNil(entry?["menuItemLocations"])
        // The other app is untouched, its unusual location included.
        let other = result.list[3] as? [String: Any]
        let locations = other?["menuItemLocations"] as? [[String: Any]]
        XCTAssertNotNil(locations?.first?["adhocBinary"])
    }

    func testNoChangeWhenAlreadySet() {
        let result = AllowList.setting(false, for: ["com.example.b"], in: list())
        XCTAssertFalse(result.changed)
    }

    func testReportsAppsWithoutEntryAndNeverAddsOne() {
        let result = AllowList.setting(false, for: ["com.example.a", "com.example.new"], in: list())
        XCTAssertEqual(result.missing, ["com.example.new"])
        XCTAssertEqual(result.list.count, 4)
    }
}

final class MenuBarGeometryTests: XCTestCase {
    // A 1470 × 878 display with a 24-point menu bar, Cocoa coordinates.
    private let bar = CGRect(x: 0, y: 854, width: 1470, height: 24)
    private let dot = CGRect(x: 1200, y: 854, width: 32, height: 24)

    func testInsertionIndexFollowsItemCentres() {
        let frames = [CGRect(x: 1000, y: 854, width: 38, height: 24), CGRect(x: 1038, y: 854, width: 38, height: 24)]
        XCTAssertEqual(MenuBarGeometry.insertionIndex(at: 990, among: frames), 0)
        XCTAssertEqual(MenuBarGeometry.insertionIndex(at: 1030, among: frames), 1)
        XCTAssertEqual(MenuBarGeometry.insertionIndex(at: 1060, among: frames), 2)
        XCTAssertEqual(MenuBarGeometry.insertionIndex(at: 500, among: []), 0)
    }

    func testMenusHangingFromTheMenuBar() {
        let statusMenu = CGRect(x: 1150, y: 760, width: 160, height: 92)
        let contextMenu = CGRect(x: 400, y: 300, width: 160, height: 120)
        XCTAssertEqual(MenuBarGeometry.menuBarMenus([statusMenu, contextMenu], menuBars: [bar]), [statusMenu])
    }

    func testOverlaysCoveringTheMenuBarAreNotMenus() {
        // An invisible full-screen window at the menu level, as overlay utilities keep.
        let overlay = CGRect(x: 0, y: 0, width: 1470, height: 878)
        let strip = CGRect(x: 0, y: 850, width: 1470, height: 28)
        // Measured: a status item's menu hangs 1 point below the bar.
        let statusMenu = CGRect(x: 691, y: 854 - 1 - 93, width: 175, height: 93)
        XCTAssertEqual(MenuBarGeometry.menuBarMenus([overlay, strip, statusMenu], menuBars: [bar]), [statusMenu])
        XCTAssertTrue(MenuBarGeometry.isOutside(CGPoint(x: 300, y: 400), menuBars: [bar], menus: [overlay]))
        XCTAssertTrue(MenuBarGeometry.coversMenuBar(overlay, menuBars: [bar]))
        XCTAssertTrue(MenuBarGeometry.coversMenuBar(strip, menuBars: [bar]))
        XCTAssertFalse(MenuBarGeometry.coversMenuBar(statusMenu, menuBars: [bar]))
        // Measured on a 30-point bar: a popover's arrow reaches 4 points into it. It is what
        // an item opened. A window reaching past the bar's middle covers it.
        let tallBar = CGRect(x: 0, y: 848, width: 1470, height: 30)
        let popover = CGRect(x: 1111, y: 848 + 4 - 106, width: 266, height: 106)
        XCTAssertFalse(MenuBarGeometry.coversMenuBar(popover, menuBars: [tallBar]))
        XCTAssertFalse(MenuBarGeometry.coversMenuBar(CGRect(x: 0, y: 763, width: 200, height: 100), menuBars: [tallBar]))
        XCTAssertTrue(MenuBarGeometry.coversMenuBar(CGRect(x: 0, y: 764, width: 200, height: 100), menuBars: [tallBar]))
        // A popover or panel elsewhere on screen does not cover it either.
        XCTAssertFalse(MenuBarGeometry.coversMenuBar(CGRect(x: 400, y: 300, width: 300, height: 200), menuBars: [bar]))
    }

    func testWindowsAwayFromTheMenuBarAreNotWhatAnItemOpened() {
        // Reported on two 2560×1440 displays side by side with 30-point bars: Wispr Flow's
        // Flow bar, 120×72 at level 1000, listed at (3780, 1368) in window list coordinates,
        // pinned to the bottom right of the second display for good.
        let bars = [CGRect(x: 0, y: 1410, width: 2560, height: 30), CGRect(x: 2560, y: 1410, width: 2560, height: 30)]
        let flowBar = CGRect(x: 3780, y: 1440 - 1368 - 72, width: 120, height: 72)
        XCTAssertFalse(MenuBarGeometry.coversMenuBar(flowBar, menuBars: bars))
        XCTAssertFalse(MenuBarGeometry.hangsFromMenuBar(flowBar, menuBars: bars))
        // At the bottom centre, its default, or on the first display: the same.
        XCTAssertFalse(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 1220, y: 0, width: 120, height: 72), menuBars: bars))
        // A popover's arrow reaches 4 points into the bar; a SwiftUI window extra hangs 2
        // points below it; a panel may sit a little lower. Each is what an item opened.
        XCTAssertTrue(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 4000, y: 1410 + 4 - 300, width: 266, height: 300), menuBars: bars))
        XCTAssertTrue(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 4000, y: 1410 - 2 - 300, width: 266, height: 300), menuBars: bars))
        XCTAssertTrue(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 1000, y: 1410 - MenuBarGeometry.panelGap - 300, width: 266, height: 300), menuBars: bars))
        XCTAssertFalse(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 1000, y: 1410 - MenuBarGeometry.panelGap - 301, width: 266, height: 300), menuBars: bars))
        // A window covering the bar, as an overlay does, does not hang from it.
        XCTAssertFalse(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 0, y: 0, width: 2560, height: 1440), menuBars: bars))
        // Nor does a panel in the middle of the screen.
        XCTAssertFalse(MenuBarGeometry.hangsFromMenuBar(CGRect(x: 1000, y: 600, width: 300, height: 200), menuBars: bars))
    }

    func testMenusListedWithAMargin() {
        // Measured on a 1920×1080 main display with a 30-point bar, in window list (top-left)
        // coordinates: MonitorControl's menu listed on screen as 386×408 at (1344, -44), and
        // off screen as the menu itself, 236×258 at (1419, 31), hanging 1 point below the bar.
        let listed = CGRect(x: 1344, y: -44, width: 386, height: 408)
        let menu = CGRect(x: 1419, y: 31, width: 236, height: 258)
        XCTAssertEqual(MenuBarGeometry.shownFrame(listed, offScreen: [menu]), menu)
        // Ollama's, measured alongside: 460×363 at (1312, -44) around 310×213 at (1387, 31).
        let ollama = CGRect(x: 1387, y: 31, width: 310, height: 213)
        XCTAssertEqual(MenuBarGeometry.shownFrame(CGRect(x: 1312, y: -44, width: 460, height: 363), offScreen: [menu, ollama]), ollama)
        // In Cocoa coordinates the menu then hangs from the bar, and a click in it is inside.
        let bar = CGRect(x: 0, y: 1049, width: 1920, height: 31)
        let cocoaMenu = CGRect(x: 1419, y: 1080 - 31 - 258, width: 236, height: 258)
        XCTAssertEqual(MenuBarGeometry.menuBarMenus([cocoaMenu], menuBars: [bar]), [cocoaMenu])
        XCTAssertFalse(MenuBarGeometry.isOutside(CGPoint(x: 1579, y: 986), menuBars: [bar], menus: [cocoaMenu]))
        // Without such a window, nothing changes: an overlay poking above the screen still
        // covers the bar. Nor does an off-screen window that is not centred inside, the same
        // margin all round, or one that is the window itself or larger.
        let notchPanel = CGRect(x: 800, y: -20, width: 300, height: 80)
        XCTAssertEqual(MenuBarGeometry.shownFrame(notchPanel, offScreen: []), notchPanel)
        XCTAssertEqual(MenuBarGeometry.shownFrame(listed, offScreen: [CGRect(x: 1419, y: 31, width: 200, height: 258)]), listed)
        XCTAssertEqual(MenuBarGeometry.shownFrame(listed, offScreen: [CGRect(x: 1350, y: 31, width: 236, height: 258)]), listed)
        XCTAssertEqual(MenuBarGeometry.shownFrame(listed, offScreen: [listed, listed.insetBy(dx: -10, dy: -10)]), listed)
        XCTAssertEqual(MenuBarGeometry.shownFrame(listed, offScreen: [listed.insetBy(dx: 192, dy: 192)]), listed)
    }

    func testWindowsThatShowNothing() {
        // Measured: MonitorControl's "Gamma Activity Enforcer", on screen for good.
        XCTAssertFalse(MenuBarGeometry.isVisible(CGRect(x: 0, y: 0, width: 1, height: 1), alpha: 0.01))
        XCTAssertFalse(MenuBarGeometry.isVisible(CGRect(x: 0, y: 0, width: 1, height: 1), alpha: 1))
        XCTAssertFalse(MenuBarGeometry.isVisible(CGRect(x: 400, y: 300, width: 300, height: 200), alpha: 0.01))
        XCTAssertFalse(MenuBarGeometry.isVisible(CGRect(x: 400, y: 300, width: 300, height: 200), alpha: 0))
        // A popover, a menu.
        XCTAssertTrue(MenuBarGeometry.isVisible(CGRect(x: 1111, y: 746, width: 266, height: 106), alpha: 1))
        XCTAssertTrue(MenuBarGeometry.isVisible(CGRect(x: 691, y: 760, width: 175, height: 93), alpha: 0.5))
    }

    func testOutsideClicks() {
        let menu = CGRect(x: 1150, y: 760, width: 160, height: 92)
        let drawer = CGRect(x: 1100, y: 810, width: 200, height: 38)
        XCTAssertFalse(MenuBarGeometry.isOutside(CGPoint(x: 700, y: 866), menuBars: [bar], menus: []))
        XCTAssertFalse(MenuBarGeometry.isOutside(CGPoint(x: 1200, y: 800), menuBars: [bar], menus: [menu]))
        XCTAssertFalse(MenuBarGeometry.isOutside(CGPoint(x: 1150, y: 820), menuBars: [bar], menus: [], keep: [drawer]))
        XCTAssertTrue(MenuBarGeometry.isOutside(CGPoint(x: 700, y: 400), menuBars: [bar], menus: [menu], keep: [drawer]))
    }

    func testDrawerHangsUnderTheDotInsideTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 878)
        let origin = MenuBarGeometry.drawerOrigin(size: CGSize(width: 120, height: 38), under: dot, in: screen)
        XCTAssertEqual(origin.x, 1156)
        XCTAssertEqual(origin.y, 854 - 6 - 38)
        // Near the right edge it is pushed back inside.
        let edgeDot = CGRect(x: 1440, y: 854, width: 28, height: 24)
        let pushed = MenuBarGeometry.drawerOrigin(size: CGSize(width: 120, height: 38), under: edgeDot, in: screen)
        XCTAssertEqual(pushed.x, 1470 - 8 - 120)
    }
}

final class PreferredPositionsTests: XCTestCase {
    private let positions: [String: Double] = [
        "module:Clock": 0,
        "status:com.example.app::Item-0": 213,
        "status:com.example.app::Item-1": 251,
        "status:com.example.application::Item-0": 175,
    ]

    func testKeysMatchTheWholeBundleID() {
        XCTAssertEqual(PreferredPositions.keys(of: "com.example.app", in: positions),
                       ["status:com.example.app::Item-0", "status:com.example.app::Item-1"])
        XCTAssertEqual(PreferredPositions.position(of: "com.example.application", in: positions), 175)
        XCTAssertNil(PreferredPositions.position(of: "com.example.other", in: positions))
    }

    func testBetweenNeighbours() {
        XCTAssertEqual(PreferredPositions.between(251, and: 213), 232)
        XCTAssertEqual(PreferredPositions.between(nil, and: 213), 214)
        XCTAssertEqual(PreferredPositions.between(117, and: nil), 116)
        XCTAssertEqual(PreferredPositions.between(1, and: nil), 0.5)
        XCTAssertNil(PreferredPositions.between(nil, and: nil))
    }
}
