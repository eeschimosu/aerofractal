@testable import AppBundle
import Common
import XCTest

@MainActor
final class ArrangeCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testColumnsBySideOfDesktop() async {
        let workspace = Workspace.get(byName: name)
        let desktop = workspace.desktop
        // Centres: 1 and 2 left of the Desktop's centre (x = 960), 3-6 right of it; 5 sits above 6
        let frames: [UInt32: Rect] = [
            2: Rect(topLeftX: 500, topLeftY: 100, width: 300, height: 300),
            1: Rect(topLeftX: 50, topLeftY: 600, width: 300, height: 300),
            4: Rect(topLeftX: 1300, topLeftY: 100, width: 300, height: 300),
            3: Rect(topLeftX: 1000, topLeftY: 500, width: 300, height: 300),
            6: Rect(topLeftX: 1550, topLeftY: 700, width: 300, height: 300),
            5: Rect(topLeftX: 1600, topLeftY: 100, width: 300, height: 300),
        ]
        for (id, rect) in frames.sorted(by: { $0.key > $1.key }) {
            TestWindow.new(id: id, parent: desktop, rect: rect).placeFloat(at: rect)
        }
        assertTrue(Window.get(byId: 1)!.focusWindow())

        assertEquals(await parseCommand("arrange").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 0)
        assertEquals(
            workspace.layoutDescription,
            .workspace([.h_tiles([.window(1), .window(2), .desktop([]), .window(3), .window(4), .v_tiles([.window(5), .window(6)])])]),
        )
        let root = workspace.rootTilingContainer
        for child in root.children {
            assertEquals(child.getWeight(.h), desktop.getWeight(.h))
        }
    }

    func testNothingToArrangeFails() async {
        let workspace = Workspace.get(byName: name)
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        _ = workspace.desktop
        assertTrue(Window.get(byId: 1)!.focusWindow())
        assertEquals(await parseCommand("arrange").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 2)
    }
}
