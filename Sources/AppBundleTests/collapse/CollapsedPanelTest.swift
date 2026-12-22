@testable import AppBundle
import Common
import XCTest

@MainActor
private final class FakeCollapsePresenter: CollapsePresenter {
    private(set) var shows: [[CollapsedDisplay]] = []
    private(set) var hides = 0

    func show(_ displays: [CollapsedDisplay]) { shows.append(displays) }
    func hideAll() { hides += 1 }
}

/// Ghostty 1 | (Chrome 2 / Notes 3), with Notes too short to use
@MainActor
final class CollapsedPanelTest: XCTestCase {
    private var stage: StageController { StageController.shared }
    private let presenter = FakeCollapsePresenter()
    private let provider = FakeStagePictureProvider()
    private var workspace: Workspace!
    private var column: TilingContainer!
    private var notes: TestWindow!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        stage.tearDown()
        stage.presenter = FakeStagePresenter()
        stage.provider = provider
        stage.requestLayoutAfterAbort = {}
        CollapseController.shared.presenter = presenter
        workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let ghostty = TestWindow.new(id: 1, parent: root)
        column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        _ = TestWindow.new(id: 2, parent: column, adaptiveWeight: 900)
        notes = TestWindow.new(id: 3, parent: column, adaptiveWeight: 100)
        check(ghostty.focusWindow())
    }

    override func tearDown() async throws {
        stage.tearDown()
        stage.presenter = nil
        stage.provider = nil
        stage.requestLayoutAfterAbort = { scheduleCancellableCompleteRefreshSession(.stage) }
        CollapseController.shared.presenter = CollapsedPanelPresenter()
    }

    func testClickZoomsInAndTheWindowIsWholeAgain() throws {
        let tile = try XCTUnwrap(workspace.collapsedTiles.first)
        assertEquals(tile.kind, .icon(windowId: 3))

        assertTrue(CollapseController.shared.zoom(to: tile, in: workspace))
        assertTrue(workspace.cameraRoot === notes)
        assertTrue(focus.windowOrNil === notes)
        // Framed, it re-lays out at screen size (film 1:39)
        assertEquals(workspace.collapsedTiles, [])
        assertEquals(workspace.layoutGeometry.windowFrames[3]?.size, workspace.layoutRect.size)

        // A lined group goes to its container, focus inside it
        _ = workspace.changeCameraWithHistory {
            workspace.setCamera(nil)
            return true
        }
        let group = CollapsedTile(kind: .group(lines: []), rect: .init(topLeftX: 0, topLeftY: 0, width: 1, height: 1), target: .container(ObjectIdentifier(column)), windowIds: [2, 3])
        assertTrue(CollapseController.shared.zoom(to: group, in: workspace))
        assertTrue(workspace.cameraRoot === column)
        assertTrue(column.allLeafWindowsRecursive.contains { focus.windowOrNil === $0 })
        // A tile from before the window closed does nothing
        notes.unbindFromParent()
        assertFalse(CollapseController.shared.zoom(to: tile, in: workspace))
    }

    func testPanelsHideWhileTheStageMoves() async throws {
        assertFalse(stage.interceptLayout())
        try await workspace.layoutWorkspace()
        CollapseController.shared.refresh()
        assertEquals(presenter.shows.last?.map { $0.tiles.map(\.kind) }, [[.icon(windowId: 3)]])
        assertEquals(CollapseController.shared.collapsedAtRest, [3])

        check(try XCTUnwrap(Window.get(byId: 2)).focusWindow())
        _ = await parseCommand("zoom-in").cmdOrDie.run(.defaultEnv)
        assertTrue(workspace.cameraRoot === column)
        assertTrue(stage.interceptLayout())
        CollapseController.shared.refresh()
        assertEquals(presenter.hides, 1)
        assertEquals(presenter.shows.count, 1)
        // Still what the screen showed: its window is parked, so the stage draws it without a display-shot picture
        assertEquals(CollapseController.shared.collapsedAtRest, [3])
        await stage.task?.value
        assertEquals(provider.calls.first?.map(\.windowId).sorted(), [1, 2])
    }
}
