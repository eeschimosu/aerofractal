@testable import AppBundle
import Common
import XCTest

@MainActor
final class RectCameraTest: XCTestCase {
    private var workspace: Workspace!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
        // 11 | 12
        TestWindow.new(id: 11, parent: workspace.rootTilingContainer, rect: Rect(topLeftX: 0, topLeftY: 0, width: 100, height: 100))
        TestWindow.new(id: 12, parent: workspace.rootTilingContainer, rect: Rect(topLeftX: 0, topLeftY: 0, width: 100, height: 100))
        assertTrue(Window.get(byId: 12)!.focusWindow())
    }

    private func window(_ id: UInt32) -> Window { Window.get(byId: id)! }

    private func assertClose(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 0.5, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(abs(a - b) <= tolerance, "\(a) vs \(b)", file: file, line: line)
    }

    func testNodeAnchorResolvesToRect() throws {
        let fraction = try XCTUnwrap(workspace.fraction(of: window(12), in: workspace.canvasGeometry))
        assertClose(fraction.minX, 0.5, 0.01)
        assertClose(fraction.width, 0.5, 0.01)
        assertClose(fraction.minY, 0, 0.001)
        assertClose(fraction.height, 1, 0.001)
        assertEquals(workspace.cameraFraction, RectCamera.unit)
        workspace.setCamera(window(12))
        assertEquals(workspace.cameraFraction, fraction) // a node camera is its node's rect
        // The rect anchor round-trips through the history; the node anchor keeps its shape
        workspace.setCamera(rect: fraction)
        assertNil(workspace.cameraRoot)
        assertEquals(workspace.cameraAnchor.rect, fraction)
        workspace.setCamera(nil)
        workspace.applyCamera(.rect(fraction))
        assertEquals(workspace.cameraRect, fraction)
        workspace.applyCamera(.windows([12]))
        assertNil(workspace.cameraRect)
        assertTrue(workspace.cameraRoot === window(12))
    }

    func testRectCameraMapsLayout() throws {
        let fraction = try XCTUnwrap(workspace.fraction(of: window(12), in: workspace.canvasGeometry))
        workspace.setCamera(rect: fraction)
        let layout = workspace.layoutRect
        let framed = try XCTUnwrap(workspace.layoutGeometry.frame(of: window(12))?.physical)
        XCTAssertTrue(framed.isClose(to: layout, tolerance: 0.5), "\(framed) vs \(layout)")
        let left = try XCTUnwrap(workspace.layoutGeometry.frame(of: window(11))?.physical)
        assertTrue(left.maxX <= layout.minX) // the rest of the root lands around the screen
        assertTrue(workspace.cameraTargets[11]!.isClose(to: left, tolerance: 0.5))
    }

    func testOutsideWindowsParked() async throws {
        let fraction = try XCTUnwrap(workspace.fraction(of: window(12), in: workspace.canvasGeometry))
        workspace.setCamera(rect: fraction)
        assertEquals(workspace.windowsToPark.map(\.windowId), [11])
        try await workspace.layoutWorkspace()
        let parked = window(11) as! TestWindow
        assertEquals(parked.setAxFrameCount, 0) // parked, not moved off screen
        let axRect = try await window(12).getAxRect(.cancellable)
        let framed = try XCTUnwrap(axRect)
        assertTrue(framed.isClose(to: workspace.layoutRect, tolerance: 0.5))
    }

    func testPartiallyVisibleWindowKeepsOffscreenFrame() async throws {
        workspace.setCamera(rect: CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
        assertEquals(workspace.windowsToPark, [])
        try await workspace.layoutWorkspace()
        let layout = workspace.layoutRect
        let axRect = try await window(11).getAxRect(.cancellable)
        let partial = try XCTUnwrap(axRect)
        XCTAssertTrue(partial.minX < layout.minX && partial.maxX > layout.minX, "\(partial)") // half of it off screen
        assertTrue(partial.isClose(to: workspace.layoutGeometry.frame(of: window(11))!.physical, tolerance: 0.5))
        let fraction = try XCTUnwrap(workspace.fraction(of: window(11), in: workspace.canvasGeometry))
        assertClose(partial.width, fraction.width / 0.5 * layout.width, 1) // twice its width without the camera
    }
}
