@testable import AppBundle
import Common
import XCTest

@MainActor
final class MenuModelTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        StateStore.shared.update { $0.views = [:] }
    }

    private var workspace: Workspace!
    private var vTiles: TilingContainer!

    // root h [11, v [12, 13], Desktop [20]]
    private func setUpFixture() {
        workspace = focus.workspace
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 11, parent: $0)
            vTiles = TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 12, parent: $0)
                TestWindow.new(id: 13, parent: $0)
            }
        }
        TestWindow.new(id: 20, parent: workspace.desktop)
        assertTrue(Window.get(byId: 13)!.focusWindow())
    }

    func testHeaderNamesWhatTheCameraShows() {
        setUpFixture()
        let app = TestApp.shared.name!
        assertEquals(spaceName(of: workspace), "Everything")
        workspace.setCamera(workspace.desktop)
        assertEquals(spaceName(of: workspace), "Desktop")
        workspace.setCamera(Window.get(byId: 13))
        assertEquals(spaceName(of: workspace), app)
        workspace.setCamera(vTiles)
        assertEquals(spaceName(of: workspace), "\(app) + 1")
    }

    func testSavedViewsSubmenuState() async {
        setUpFixture()
        workspace.setCamera(vTiles)
        await parseCommand("save-view 2").cmdOrDie.run(.defaultEnv)
        workspace.setCamera(nil)
        await parseCommand("save-view 5").cmdOrDie.run(.defaultEnv)
        workspace.setCamera(vTiles)

        let slots = savedViewSlots(of: workspace, views: StateStore.shared.state.views)
        assertEquals(slots.map(\.slot), Array(1 ... 9))
        assertEquals(slots.filter(\.isSaved).map(\.slot), [2, 5])
        assertEquals(slots.filter(\.isCurrent).map(\.slot), [2])

        workspace.setCamera(nil)
        assertEquals(savedViewSlots(of: workspace, views: StateStore.shared.state.views).filter(\.isCurrent).map(\.slot), [5])
    }
}
