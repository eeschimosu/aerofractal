@testable import AppBundle
import Common
import XCTest

@MainActor
final class PinchSettleTest: XCTestCase {
    private var workspace: Workspace!
    private var column: TilingContainer!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
        // (11 / 12) | Desktop[21]
        workspace.rootTilingContainer.apply {
            column = TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 11, parent: $0)
                TestWindow.new(id: 12, parent: $0)
            }
        }
        let floatRect = Rect(topLeftX: 1200, topLeftY: 300, width: 400, height: 300)
        TestWindow.new(id: 21, parent: workspace.desktop, rect: floatRect).placeFloat(at: floatRect)
        assertTrue(Window.get(byId: 11)!.focusWindow())
        try await workspace.layoutWorkspace()
    }

    private func fraction(_ node: TreeNode) -> CGRect { workspace.fraction(of: node, in: workspace.canvasGeometry)! }

    func testPinchInSettlesOnWindow() {
        let window = Window.get(byId: 12)!
        // Pinched in past window 12, off-centre: still its rect fits best
        let camera = RectCamera.scaled(fraction(window), by: 0.2, around: CGPoint(x: 0.3, y: 0.6))
        assertTrue(workspace.bestFit(for: camera) === window)
        assertFalse(workspace.settleCandidates.contains { $0.node === Window.get(byId: 21) }) // floats live inside the Desktop
    }

    func testPinchOnFloatSettlesOnDesktop() {
        // Film 2:00.75-2:01.0: pinching in on the float overshoots, the view settles on the Desktop
        let desktop = workspace.desktop
        let camera = RectCamera.scaled(fraction(desktop), by: -0.15, around: CGPoint(x: 0.5, y: 0.5))
        assertTrue(workspace.bestFit(for: camera) === desktop)
        _ = workspace.changeCameraWithHistory {
            workspace.setCamera(workspace.bestFit(for: camera))
            return true
        }
        workspace.focusInsideCamera()
        assertTrue(workspace.cameraRoot === desktop)
        assertEquals(focus.windowOrNil?.windowId, 21) // the focus follows, so the camera doesn't widen back
    }

    func testPinchOutSettlesOnRoot() {
        workspace.setCamera(column)
        var camera = workspace.cameraFraction
        for _ in 0 ..< 12 { camera = RectCamera.scaled(camera, by: -0.1, around: CGPoint(x: 0.5, y: 0.5)) }
        assertTrue(camera.width > 1) // the whole layout is a picture smaller than the screen
        assertTrue(workspace.bestFit(for: camera) === workspace.rootTilingContainer)
        workspace.setCamera(workspace.bestFit(for: camera))
        assertNil(workspace.cameraRoot)
        assertNil(workspace.cameraRect)
    }
}
