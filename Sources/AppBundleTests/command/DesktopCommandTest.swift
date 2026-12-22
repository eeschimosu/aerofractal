@testable import AppBundle
import Common
import XCTest

@MainActor
final class DesktopCommandTest: XCTestCase {
    private var workspace: Workspace!
    private var desktop: Desktop!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
    }

    /// 1 | Desktop[3] | 2, weights 1 : 2 : 1
    private func setUpFixture() {
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        desktop = workspace.desktop
        desktop.setWeight(.h, 2)
        TestWindow.new(id: 2, parent: root)
        let rect = Rect(topLeftX: 800, topLeftY: 300, width: 300, height: 200)
        TestWindow.new(id: 3, parent: desktop, rect: rect).placeFloat(at: rect)
        assertTrue(Window.get(byId: 1)!.focusWindow())
    }

    @discardableResult
    private func run(_ command: String) async -> CmdResult {
        await parseCommand(command).cmdOrDie.run(.defaultEnv)
    }

    func testParse() {
        assertNil(parseCommand("desktop toggle").errorOrNil)
        assertNil(parseCommand("desktop hide").errorOrNil)
        assertNil(parseCommand("desktop show").errorOrNil)
        assertNotNil(parseCommand("desktop").errorOrNil)
        assertNotNil(parseCommand("desktop foo").errorOrNil)
    }

    func testHideParksFloatsAndReflows() async throws {
        setUpFixture()
        assertEquals(await run("desktop hide").exitCode.rawValue, 0)
        assertTrue(desktop.isHidden)
        assertTrue(desktop.parent === workspace)
        assertEquals(workspace.windowsToPark.map(\.windowId), [3])
        assertEquals(workspace.rootTilingContainer.children.map { ($0 as? Window)?.windowId }, [1, 2])

        try await workspace.layoutWorkspace()
        let w1 = try await Window.get(byId: 1)!.getAxRect(.cancellable)!
        let w2 = try await Window.get(byId: 2)!.getAxRect(.cancellable)!
        assertEquals(w1.width + w2.width, workspace.layoutRect.width)
    }

    func testShowReturnsToSlot() async {
        setUpFixture()
        await run("desktop toggle")
        assertTrue(desktop.isHidden)
        await run("desktop toggle")
        assertFalse(desktop.isHidden)
        let root = workspace.rootTilingContainer
        assertTrue(root.children[1] === desktop)
        let total = root.children.map { $0.getWeight(.h) }.reduce(0, +)
        assertEquals(desktop.getWeight(.h) / total, 0.5)
        assertEquals(workspace.windowsToPark, [])
    }

    func testShowBesideNeighbourWhenParentIsGone() async {
        // 1 | (Desktop / 2)
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        desktop = workspace.desktop
        desktop.bind(to: column, adaptiveWeight: 1, index: 0)
        TestWindow.new(id: 2, parent: column)
        let rect = Rect(topLeftX: 800, topLeftY: 300, width: 300, height: 200)
        TestWindow.new(id: 3, parent: desktop, rect: rect).placeFloat(at: rect)
        assertTrue(Window.get(byId: 1)!.focusWindow())

        await run("desktop hide")
        // The column is gone: 2 moved up into the root
        Window.get(byId: 2)!.bind(to: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        column.unbindFromParent()
        await run("desktop show")
        assertTrue(desktop.parent === root)
        assertEquals(desktop.ownIndex, 1) // left of 2, its recorded right neighbour
    }

    func testHideRefusedWhenDesktopIsAlone() async {
        let rect = Rect(topLeftX: 100, topLeftY: 100, width: 400, height: 300)
        TestWindow.new(id: 1, parent: workspace.desktop, rect: rect).placeFloat(at: rect)
        assertTrue(Window.get(byId: 1)!.focusWindow())
        assertEquals(await run("desktop hide").exitCode.rawValue, 2)
        assertFalse(workspace.desktop.isHidden)
        assertEquals(workspace.windowsToPark, [])
    }

    func testNewWindowShowsHiddenDesktop() async {
        setUpFixture()
        await run("desktop hide")
        let data = newWindowBindingData(.window, workspace)
        assertTrue(data.parent === desktop)
        assertFalse(desktop.isHidden)
        assertTrue(workspace.rootTilingContainer.children[1] === desktop)
    }
}
