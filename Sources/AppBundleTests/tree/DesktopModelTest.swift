@testable import AppBundle
import Common
import XCTest

@MainActor
final class DesktopModelTest: XCTestCase {
    private var workspace: Workspace!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
    }

    private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Rect {
        Rect(topLeftX: x, topLeftY: y, width: w, height: h)
    }

    /// What `MacWindow.getOrRegister` does for a window macOS reports with `type` at `rect`
    @discardableResult
    private func detect(_ id: UInt32, _ type: AxUiElementWindowType = .window, at rect: Rect) -> TestWindow {
        let data = newWindowBindingData(type, workspace)
        let window = TestWindow.new(id: id, parent: data.parent, adaptiveWeight: data.adaptiveWeight, rect: rect)
        if window.isFloating { window.placeFloat(at: rect) }
        return window
    }

    func testFirstRunRootHoldsOnlyDesktop() {
        detect(1, at: r(100, 100, 800, 600))
        detect(2, at: r(400, 300, 900, 500))
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.desktop([.window(1), .window(2)])])]))
        assertTrue(workspace.rootTilingContainer.children.singleOrNil() === workspace.desktop)
        assertEquals(workspace.rootTilingContainer.dockedWindowsRecursive, [])
    }

    func testExistingWindowsFloatAtTheirFrames() async throws {
        let frames: [UInt32: Rect] = [
            1: r(100, 100, 800, 600),
            2: r(900, 400, 600, 500),
            3: workspace.workspaceMonitor.visibleRect, // maximized
        ]
        for (id, rect) in frames.sorted(by: { $0.key < $1.key }) { detect(id, at: rect) }
        try await workspace.layoutWorkspace()
        for (id, rect) in frames {
            let actual = try await Window.get(byId: id)!.getAxRect(.cancellable)!
            assertTrue(actual.isClose(to: rect, tolerance: 0.001))
            assertNotNil(Window.get(byId: id)!.floatPlacement)
        }
        assertEquals(workspace.floats.map(\.windowId), [1, 2, 3])
    }

    func testOffscreenWindowIsClampedAtBind() async throws {
        let desktop = workspace.workspaceMonitor.visibleRect // the lone Desktop's float area
        let offscreen = detect(1, at: r(1500, 700, 600, 500)) // hangs off the right and bottom edges
        let huge = detect(2, at: r(-100, -50, 2500, 1200)) // larger than the Desktop
        for window in [offscreen, huge] {
            let p = try XCTUnwrap(window.floatPlacement)
            for fraction in [p.x, p.y, p.width, p.height, p.x + p.width, p.y + p.height] {
                assertTrue((0 ... 1).contains(fraction))
            }
        }
        try await workspace.layoutWorkspace()
        // Pulled inside at its own size, then never leaves the Desktop
        let offscreenRect = try await offscreen.getAxRect(.cancellable)!
        let hugeRect = try await huge.getAxRect(.cancellable)!
        assertTrue(offscreenRect.isClose(to: r(desktop.maxX - 600, desktop.maxY - 500, 600, 500), tolerance: 0.001))
        assertTrue(hugeRect.isClose(to: desktop, tolerance: 0.001))
    }

    func testNewWindowFloats() {
        let docked = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        check(docked.focusWindow())
        let before = workspace.rootTilingContainer.dockedWindowsRecursive
        let window = detect(2, at: r(300, 300, 640, 480))
        assertTrue(window.parent === workspace.desktop)
        assertEquals(workspace.rootTilingContainer.dockedWindowsRecursive, before)
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1), .desktop([.window(2)])])]))
    }

    func testDialogGoesToPopupContainer() async throws {
        let dialog = detect(1, .dialog, at: r(700, 400, 400, 200))
        defer { dialog.unbindFromParent() }
        assertTrue(dialog.parent === macosPopupWindowsContainer)
        assertNil(workspace.existingDesktop)
        assertNil(dialog.floatPlacement)
        try await workspace.layoutWorkspace()
        assertEquals(try await dialog.getAxRect(.cancellable), r(700, 400, 400, 200))
    }

    func testDesktopRelations() {
        let root = workspace.rootTilingContainer
        let desktop = workspace.desktop
        let window = TestWindow.new(id: 1, parent: desktop)
        assertEquals(getChildParentRelation(child: window, parent: desktop), .floatingWindow)
        assertEquals(getChildParentRelation(child: desktop, parent: root), .tiling(parent: root))
        assertNil(getChildParentRelationOrNil(child: root, parent: desktop))
        assertNil(getChildParentRelationOrNil(child: desktop, parent: macosPopupWindowsContainer))
        assertNil(getChildParentRelationOrNil(child: desktop, parent: macosMinimizedWindowsContainer))

        desktop.bind(to: workspace, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
        assertEquals(getChildParentRelation(child: desktop, parent: workspace), .shimContainerRelation)
        assertTrue(desktop.isHidden)
        assertTrue(workspace.desktop === desktop) // still exactly one
        assertEquals(workspace.windowsToPark, [window]) // a hidden Desktop's floats park
    }

    func testNormalizeKeepsRootWithOnlyDesktop() {
        config.enableNormalizationFlattenContainers = true
        TestWindow.new(id: 1, parent: workspace.desktop)
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.desktop([.window(1)])])]))

        let docked = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        workspace.normalizeContainers()
        docked.unbindFromParent() // The last docked window closes
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.desktop([.window(1)])])]))
    }

    func testNormalizeFlattensSingleDesktopContainer() {
        config.enableNormalizationFlattenContainers = true
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        let desktop = Desktop(parent: column, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        TestWindow.new(id: 2, parent: desktop)
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1), .desktop([.window(2)])])]))
        assertTrue(desktop.parent === workspace.rootTilingContainer)
    }

    func testCameraOnDockedParksFloats() {
        let docked = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let float = TestWindow.new(id: 2, parent: workspace.desktop)
        workspace.setCamera(docked)
        assertEquals(workspace.windowsToPark, [float])
        assertNil(workspace.layoutGeometry.frame(of: workspace.desktop))
    }

    func testCameraOnDesktopParksDocked() {
        let docked = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let float = TestWindow.new(id: 2, parent: workspace.desktop)
        float.floatPlacement = FloatPlacement(x: 0, y: 0, width: 0.5, height: 0.5)
        workspace.setCamera(workspace.desktop)
        assertEquals(workspace.windowsToPark, [docked])
        let geometry = workspace.layoutGeometry
        assertEquals(geometry.frame(of: workspace.desktop)?.physical, workspace.layoutRect)
        assertEquals(geometry.windowFrames[2], FloatPlacement(x: 0, y: 0, width: 0.5, height: 0.5).rect(in: workspace.workspaceMonitor.visibleRect))
        assertNotNil(workspace.cameraTargets[1]) // parked off-screen by the camera transform
    }

    func testNewWindowBindsOnItsOwnDisplay() {
        let left = FakeMonitor(name: "left", rect: r(0, 0, 1920, 1080))
        let right = FakeMonitor(name: "right", rect: r(1920, 0, 2560, 1440))
        assertEquals(newWindowMonitor(r(2200, 300, 800, 600), among: [left, right])?.name, "right")
        assertEquals(newWindowMonitor(r(100, 100, 800, 600), among: [left, right])?.name, "left")
        assertEquals(newWindowMonitor(r(1700, 100, 800, 600), among: [left, right])?.name, "right") // by its centre
        assertNil(newWindowMonitor(nil, among: [left, right])) // no frame: the caller falls back to the focused workspace
    }
}

private struct FakeMonitor: Monitor {
    let name: String
    let rect: Rect
    var monitorAppKitNsScreenScreensId: Int { 1 }
    var visibleRect: Rect { rect }
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
    var isMain: Bool { false }
}
