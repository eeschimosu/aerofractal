@testable import AppBundle
import Common
import XCTest

private struct FixtureMonitor: Monitor {
    var monitorAppKitNsScreenScreensId = 2
    var name = "right"
    var rect = Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080)
    var visibleRect = Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080)
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
    var isMain = false
}

@MainActor
final class DisplayRemovalTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }
    override func tearDown() async throws { gcMonitors([mainMonitor]) }

    func testOrphanWindowsFloatOnSurvivingDesktop() async throws {
        let right = FixtureMonitor()
        gcMonitors([mainMonitor, right])
        let survivor = mainMonitor.activeWorkspace
        let orphan = right.activeWorkspace
        assertTrue(survivor !== orphan)

        // The right display: root h [1, Desktop [2]], each half of 1920 x 1080
        TestWindow.new(id: 1, parent: orphan.rootTilingContainer)
        let float = TestWindow.new(id: 2, parent: orphan.desktop)
        float.floatPlacement = FloatPlacement(x: 0.5, y: 0, width: 0.5, height: 0.5)
        TestWindow.new(id: 3, parent: survivor.desktop).placeFloat(at: Rect(topLeftX: 10, topLeftY: 10, width: 300, height: 200))

        gcMonitors([mainMonitor]) // the right display goes away
        assertTrue(mainMonitor.activeWorkspace === survivor)
        assertTrue(orphan.isEffectivelyEmpty)
        assertEquals(survivor.layoutDescription, .workspace([.h_tiles([.desktop([.window(3), .window(1), .window(2)])])]))
        // Proportional: the docked left half stays the left half, the float keeps its quarter of the display
        assertEquals(Window.get(byId: 1)?.floatPlacement, FloatPlacement(x: 0, y: 0, width: 0.5, height: 1))
        assertEquals(Window.get(byId: 2)?.floatPlacement, FloatPlacement(x: 0.75, y: 0, width: 0.25, height: 0.5))

        try await survivor.layoutWorkspace()
        let rect = try await Window.get(byId: 1)?.getAxRect(.cancellable)
        assertEquals(rect, Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1080))
    }

    func testOrphansShowAHiddenSurvivingDesktop() {
        let right = FixtureMonitor()
        gcMonitors([mainMonitor, right])
        let survivor = mainMonitor.activeWorkspace
        let orphan = right.activeWorkspace
        TestWindow.new(id: 3, parent: survivor.rootTilingContainer)
        survivor.desktop.bind(to: survivor.rootTilingContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        assertTrue(survivor.hideDesktop())
        TestWindow.new(id: 1, parent: orphan.rootTilingContainer)

        gcMonitors([mainMonitor])
        assertFalse(survivor.desktop.isHidden)
        assertEquals(survivor.layoutDescription, .workspace([.h_tiles([.window(3), .desktop([.window(1)])])]))
    }
}
