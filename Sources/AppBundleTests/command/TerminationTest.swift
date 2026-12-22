@testable import AppBundle
import Common
import XCTest

@MainActor
final class TerminationTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    private func assertOnScreen(_ frames: [UInt32: Rect], _ ids: [UInt32], in visible: Rect, file: StaticString = #filePath, line: UInt = #line) {
        assertEquals(frames.keys.sorted(), ids, file: file, line: line)
        for (id, frame) in frames {
            let onScreen = frame.minX >= visible.minX && frame.maxX <= visible.maxX && frame.minY >= visible.minY && frame.maxY <= visible.maxY
            assertEquals(onScreen && frame.width > 0 && frame.height > 0, true, additionalMsg: "\(id): \(frame)", file: file, line: line)
        }
    }

    func testQuitFramesAreOnScreen() async throws {
        let workspace = Workspace.get(byName: name)
        let visible = workspace.workspaceMonitor.visibleRect
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        TilingContainer.newVTiles(parent: root, adaptiveWeight: 1, index: INDEX_BIND_LAST).apply {
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }
        let desktop = workspace.desktop
        let offscreen = Rect(topLeftX: 1800, topLeftY: 900, width: 700, height: 600)
        TestWindow.new(id: 4, parent: desktop, rect: offscreen).placeFloat(at: offscreen)
        assertTrue(Window.get(byId: 1)!.focusWindow())

        // Camera on 1: 2, 3 and the float are parked off screen, but quit frames are the whole layout's
        workspace.setCamera(Window.get(byId: 1))
        try await workspace.layoutWorkspace()
        let frames = computeQuitFrames()
        assertOnScreen(frames, [1, 2, 3, 4], in: visible)
        let canvas = workspace.canvasGeometry.windowFrames
        for id: UInt32 in [1, 2, 3] {
            assertTrue(frames[id]!.isClose(to: canvas[id]!, tolerance: 0.001))
        }

        // A hidden Desktop's floats come back at their placement
        workspace.setCamera(nil)
        assertTrue(workspace.hideDesktop())
        assertOnScreen(computeQuitFrames(), [1, 2, 3, 4], in: visible)
    }

    func testClampedIntoBounds() {
        let bounds = Rect(topLeftX: 0, topLeftY: 0, width: 100, height: 100)
        let clamped = Rect(topLeftX: 80, topLeftY: -20, width: 50, height: 300).clamped(into: bounds)
        assertEquals(clamped, Rect(topLeftX: 50, topLeftY: 0, width: 50, height: 100))
    }
}
