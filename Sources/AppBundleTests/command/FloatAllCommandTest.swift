@testable import AppBundle
import Common
import XCTest

@MainActor
final class FloatAllCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testEveryWindowFloatsAtItsRect() async throws {
        let workspace = Workspace.get(byName: name)
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        TilingContainer.newVTiles(parent: root, adaptiveWeight: 1, index: INDEX_BIND_LAST).apply {
            TestWindow.new(id: 2, parent: $0)
            TestWindow.new(id: 3, parent: $0)
        }
        let desktop = workspace.desktop
        let floatRect = Rect(topLeftX: 1500, topLeftY: 100, width: 200, height: 200)
        TestWindow.new(id: 4, parent: desktop, rect: floatRect).placeFloat(at: floatRect)
        assertTrue(Window.get(byId: 1)!.focusWindow())
        try await workspace.layoutWorkspace()
        var docked: [UInt32: Rect] = [:]
        for id: UInt32 in [1, 2, 3] {
            docked[id] = try await Window.get(byId: id)!.getAxRect(.cancellable)!
        }

        assertEquals(await parseCommand("float-all").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 0)
        assertTrue(root.children.singleOrNil() === desktop)
        assertEquals(workspace.floats.map(\.windowId).sorted(), [1, 2, 3, 4])
        assertNil(workspace.cameraRoot)

        let setsBefore = [1, 2, 3].map { (Window.get(byId: $0) as! TestWindow).setAxFrameCount }
        try await workspace.layoutWorkspace()
        for id: UInt32 in [1, 2, 3] {
            let window = Window.get(byId: id)!
            let placed = try XCTUnwrap(window.floatPlacement).rect(in: try XCTUnwrap(desktop.placementRect))
            assertTrue(placed.isClose(to: docked[id]!, tolerance: 0.001))
            assertTrue(try await window.getAxRect(.cancellable)!.isClose(to: docked[id]!, tolerance: 0.001))
        }
        // Nothing on screen moved, so the layout set no frame
        assertEquals([1, 2, 3].map { (Window.get(byId: $0) as! TestWindow).setAxFrameCount }, setsBefore)
    }
}
