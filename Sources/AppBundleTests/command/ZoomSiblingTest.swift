@testable import AppBundle
import Common
import XCTest

@MainActor
final class ZoomSiblingTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    private func run(_ command: String) async {
        await parseCommand(command).cmdOrDie.run(.defaultEnv)
    }

    func testNextAndPrevWrapAroundSiblings() async {
        let workspace = focus.workspace
        var vTiles: TilingContainer!
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 11, parent: $0)
            vTiles = TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 12, parent: $0)
                TestWindow.new(id: 13, parent: $0)
            }
            TestWindow.new(id: 15, parent: $0)
        }
        assertTrue(Window.get(byId: 11)!.focusWindow())
        workspace.setCamera(Window.get(byId: 11))

        await run("zoom-sibling --next")
        assertTrue(workspace.cameraRoot === vTiles)
        assertTrue(workspace.isInCamera(focus.windowOrNil!))
        await run("zoom-sibling --next")
        assertTrue(workspace.cameraRoot === Window.get(byId: 15))
        await run("zoom-sibling --next")
        assertTrue(workspace.cameraRoot === Window.get(byId: 11))
        await run("zoom-sibling --prev")
        assertTrue(workspace.cameraRoot === Window.get(byId: 15))
        assertEquals(focus.windowOrNil?.windowId, 15)

        await run("zoom-back")
        assertTrue(workspace.cameraRoot === Window.get(byId: 11))
    }

    func testRootIsANoOpAndAnEmptyDesktopIsSkipped() async {
        assertNotNil(parseCommand("zoom-sibling").errorOrNil)
        assertNotNil(parseCommand("zoom-sibling --next --prev").errorOrNil)
        let workspace = focus.workspace
        TestWindow.new(id: 11, parent: workspace.rootTilingContainer)
        _ = workspace.desktop // root [11, Desktop]
        TestWindow.new(id: 15, parent: workspace.rootTilingContainer)
        assertTrue(Window.get(byId: 11)!.focusWindow())

        let atRoot = await parseCommand("zoom-sibling --next").cmdOrDie.run(.defaultEnv)
        assertTrue(atRoot.exitCode.rawValue != 0)
        assertNil(workspace.cameraRoot)

        workspace.setCamera(Window.get(byId: 11))
        await run("zoom-sibling --next")
        assertTrue(workspace.cameraRoot === Window.get(byId: 15))
    }
}
