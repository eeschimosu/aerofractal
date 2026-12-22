@testable import AppBundle
import Common
import XCTest

/// The test monitor lays out in 1920 x 1079 with no gaps; `collapse.below` is the default 240 x 160
@MainActor
final class CollapseRuleTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
    }

    func testCollapseConfig() {
        assertEquals(defaultConfig.collapse, CollapseConfig(below: CGSize(width: 240, height: 160)))
        let result = parseConfig("collapse.below = [0, 0]")
        assertEquals(result.errors, [])
        assertEquals(result.config.collapse.below, .zero)
        assertEquals(parseConfig("collapse.below = [240]").errors.count, 1)
        assertEquals(parseConfig("collapse.below = [-1, 160]").errors.count, 1)
    }

    func testWindowBelowThresholdCollapsesToAnIcon() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let left = TestWindow.new(id: 1, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        let tall = TestWindow.new(id: 2, parent: column, adaptiveWeight: 900)
        let short = TestWindow.new(id: 3, parent: column, adaptiveWeight: 100)
        check(left.focusWindow())
        let rect = try XCTUnwrap(workspace.layoutGeometry.windowFrames[3])
        assertTrue(rect.height < 160 && rect.width >= 240)

        assertEquals(workspace.collapsedTiles, [CollapsedTile(kind: .icon(windowId: 3), rect: rect, target: .window(3), windowIds: [3])])
        assertEquals(workspace.windowsToPark, [short])
        assertFalse(workspace.windowsToPark.contains(tall))
        // In camera: it keeps its layout rect, the one its tile is drawn at
        assertEquals(workspace.cameraTargets[3], rect)
        // Parked under its tile, the layout never frames it
        try await workspace.layoutWorkspace()
        assertEquals(short.setAxFrameCount, 0)
        assertEquals(short.lastAppliedLayoutPhysicalRect, rect)
        assertEquals(tall.setAxFrameCount, 1)
    }

    func testWindowBelowItsCachedMinimumCollapses() {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let wide = TestWindow.new(id: 1, parent: root, adaptiveWeight: 1400)
        let narrow = TestWindow.new(id: 2, parent: root, adaptiveWeight: 520)
        check(wide.focusWindow())
        assertEquals(workspace.collapsedTiles, [])

        // The app refused 300 pt and read back 600: every window of the app now needs 600
        let bundleId = TestApp.shared.rawAppBundleId
        MinSizeCache.shared.record(bundleId: bundleId, target: Rect(topLeftX: 0, topLeftY: 0, width: 300, height: 400), actual: Rect(topLeftX: 0, topLeftY: 0, width: 600, height: 400))
        assertEquals(MinSizeCache.shared.minSize(bundleId: bundleId), CGSize(width: 600, height: 0))
        assertEquals(workspace.collapsedTiles.map(\.windowIds), [[2]])
        assertEquals(workspace.windowsToPark, [narrow])
    }

    func testGroupWhoseWindowsAllCollapseIsOneLinedTile() throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let big = TestWindow.new(id: 1, parent: root, adaptiveWeight: 1700)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 220)
        _ = TestWindow.new(id: 2, parent: column)
        let row = TilingContainer.newHTiles(parent: column, adaptiveWeight: 1)
        _ = TestWindow.new(id: 3, parent: row)
        _ = TestWindow.new(id: 4, parent: row)
        check(big.focusWindow())
        let geometry = workspace.layoutGeometry
        let columnRect = try XCTUnwrap(geometry.frame(of: column)?.physical)
        let rowRect = try XCTUnwrap(geometry.frame(of: row)?.physical)
        let two = try XCTUnwrap(geometry.windowFrames[2]), three = try XCTUnwrap(geometry.windowFrames[3])

        let lines = [
            Rect(topLeftX: columnRect.minX, topLeftY: two.maxY, width: columnRect.width, height: 0), // 2 / (3 | 4)
            Rect(topLeftX: three.maxX, topLeftY: rowRect.minY, width: 0, height: rowRect.height), // 3 | 4
        ]
        assertEquals(workspace.collapsedTiles, [
            CollapsedTile(kind: .group(lines: lines), rect: columnRect, target: .container(ObjectIdentifier(column)), windowIds: [2, 3, 4]),
        ])
        assertEquals(workspace.windowsToPark.map(\.windowId), [2, 3, 4])
    }

    func testFloatsAndTheDesktopNeverCollapse() throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let big = TestWindow.new(id: 1, parent: root, adaptiveWeight: 1720)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 200)
        let desktop = workspace.desktop
        desktop.bind(to: column, adaptiveWeight: 1, index: 0)
        let docked = TestWindow.new(id: 2, parent: column)
        let float = TestWindow.new(id: 3, parent: desktop)
        float.floatPlacement = FloatPlacement(x: 0.1, y: 0.1, width: 0.2, height: 0.05)
        check(big.focusWindow())
        assertTrue(try XCTUnwrap(workspace.layoutGeometry.frame(of: desktop)?.physical).width < 240)
        assertNotNil(workspace.layoutGeometry.windowFrames[3])

        // The docked window beside the Desktop collapses; the column holding the Desktop never becomes a group
        assertEquals(workspace.collapsedTiles.map(\.kind), [.icon(windowId: 2)])
        assertEquals(workspace.windowsToPark, [docked])

        // A camera on the float gives it the screen; nothing collapses there
        workspace.setCamera(float)
        assertEquals(workspace.collapsedTiles, [])
        assertFalse(workspace.collapsedWindows.contains(float))
    }
}
