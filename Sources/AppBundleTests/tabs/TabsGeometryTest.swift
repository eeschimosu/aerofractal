@testable import AppBundle
import Common
import XCTest

/// Plan v0.5 tab geometry on the 1920 x 1080 test display (layout rect 1920 x 1079, no gaps)
@MainActor
final class TabsGeometryTest: XCTestCase {
    private var workspace: Workspace!
    private var group: TilingContainer!
    private var tab12: TestWindow!
    private var tab13: TestWindow!

    /// root h [11, tabs [12, 13]], 13 active (bound last)
    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = focus.workspace
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 11, parent: root)
        group = TilingContainer(parent: root, adaptiveWeight: 1, .v, .tabs, index: INDEX_BIND_LAST)
        tab12 = TestWindow.new(id: 12, parent: group)
        tab13 = TestWindow.new(id: 13, parent: group)
        try await workspace.layoutWorkspace()
    }

    private let groupRect = Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 1079)
    private let content = Rect(topLeftX: 960, topLeftY: 34, width: 960, height: 1045)

    func testStripIsTheTop34PtOfTheGroup() async throws {
        assertEquals(group.lastAppliedLayoutPhysicalRect, groupRect)
        assertEquals(TabGeometry.stripRect(group: groupRect), Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 34))
        assertEquals(group.stripModel(titles: [:])?.rect, Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 34))
        assertEquals(group.stripModel(titles: [:])?.tabs.map(\.isActive), [false, true])
        // The active tab is the window below the strip; the strip gives back its rect for the group
        assertEquals(try await tab13.getAxRect(.cancellable), content)
        assertEquals(TabGeometry.groupRect(content: content), groupRect)
        assertEquals(Window.get(byId: 11)?.lastAppliedLayoutPhysicalRect, Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1079))
    }

    func testParkedTabsCarryTheGroupRect() {
        let frames = workspace.layoutGeometry.windowFrames
        assertEquals(frames[12], content)
        assertEquals(frames[13], content)
        assertEquals(tab12.setAxFrameCount, 0) // parked, never laid out
        assertEquals(workspace.windowsToPark.map(\.windowId), [12])
        assertEquals(StageLayerTree.liveTabRole(12), .parked)
        assertEquals(StageLayerTree.liveTabRole(11), StageTabRole.none)
        guard case .active(let strip) = StageLayerTree.liveTabRole(13) else { return XCTFail("13 should carry the strip") }
        assertEquals(strip.activeIndex, 1)
        assertEquals(strip.titles.count, 2)
        // A tab group has no seams, and is one window for the mouse
        assertTrue(workspace.seams.allSatisfy { $0.before !== tab12 && $0.after !== tab12 })
        assertTrue(CGPoint(x: 1000, y: 500).findWindowRecursively(in: workspace.rootTilingContainer, virtual: false) === tab13)
    }

    func testMruSwitchSwapsWhichTabParks() async throws {
        tab12.markAsMostRecentChild()
        assertEquals(workspace.windowsToPark.map(\.windowId), [13])
        try await workspace.layoutWorkspace()
        assertEquals(try await tab12.getAxRect(.cancellable), content)
        assertEquals(group.stripModel(titles: [:])?.tabs.map(\.isActive), [true, false])
        assertTrue(CGPoint(x: 1000, y: 500).findWindowRecursively(in: workspace.rootTilingContainer, virtual: false) === tab12)
    }
}
