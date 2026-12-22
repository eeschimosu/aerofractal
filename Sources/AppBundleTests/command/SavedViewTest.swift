@testable import AppBundle
import AppKit
import Common
import XCTest

private struct RightMonitor: Monitor {
    var monitorAppKitNsScreenScreensId = 2
    var name = "right"
    var rect = Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080)
    var visibleRect = Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080)
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
    var isMain = false
}

@MainActor
final class SavedViewTest: XCTestCase {
    private var beeps = 0
    private var workspace: Workspace!
    private var vTiles: TilingContainer!
    private var innerHTiles: TilingContainer!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        StateStore.shared.update { $0.views = [:] }
        beeps = 0
        viewBeep = { [unowned self] in beeps += 1 }
    }

    override func tearDown() async throws {
        viewBeep = { NSSound.beep() }
        viewDisplayKey = { displayUuid($0.workspaceMonitor) }
        gcMonitors([mainMonitor])
    }

    // Ghostty(11) | (Chrome(12) / (Obsidian(13) | Missive(14)))
    private func setUpFixture() {
        workspace = focus.workspace
        workspace.rootTilingContainer.apply {
            TestWindow.new(id: 11, parent: $0)
            vTiles = TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 12, parent: $0)
                innerHTiles = TilingContainer.newHTiles(parent: $0, adaptiveWeight: 1).apply {
                    TestWindow.new(id: 13, parent: $0)
                    TestWindow.new(id: 14, parent: $0)
                }
            }
        }
    }

    private func run(_ command: String) async {
        await parseCommand(command).cmdOrDie.run(.defaultEnv)
    }

    private func focusWindow(_ id: UInt32) {
        assertTrue(Window.get(byId: id)!.focusWindow())
    }

    func testSaveGotoRoundTripOverwritesAndPersistsNoTitle() async throws {
        setUpFixture()
        workspace.setCamera(innerHTiles)
        focusWindow(13)
        await run("save-view 1")

        await run("zoom-reset")
        focusWindow(11)
        await run("goto-view 1")
        assertTrue(workspace.cameraRoot === innerHTiles)
        assertEquals(focus.windowOrNil?.windowId, 13)

        // A second save to the same slot replaces the view silently
        workspace.setCamera(vTiles)
        focusWindow(12)
        await run("save-view 1")
        await run("zoom-reset")
        await run("goto-view 1")
        assertTrue(workspace.cameraRoot === vTiles)
        assertEquals(focus.windowOrNil?.windowId, 12)
        assertEquals(beeps, 0)

        let json = try XCTUnwrap(String(data: try JSONEncoder().encode(StateStore.shared.state), encoding: .utf8))
        assertTrue(json.contains("titleHash"))
        assertFalse(json.contains("TestWindow"))
        let decoded = try JSONDecoder().decode(StateStore.State.self, from: try JSONEncoder().encode(StateStore.shared.state))
        assertEquals(decoded.views, StateStore.shared.state.views)
    }

    func testMissingNodeFallsBackToNearestSurvivingAncestor() async {
        setUpFixture()
        workspace.setCamera(Window.get(byId: 13))
        focusWindow(13)
        await run("save-view 2")

        Window.get(byId: 13)!.closeAxWindow()
        await run("zoom-reset")
        focusWindow(11)
        await run("goto-view 2")
        // Obsidian is gone: its parent still holds Missive and nothing that was outside it
        assertTrue(workspace.cameraRoot === innerHTiles)
        assertEquals(focus.windowOrNil?.windowId, 14)
        assertEquals(beeps, 0)
    }

    func testNothingLeftBeepsAndMovesNothing() async {
        setUpFixture()
        workspace.setCamera(innerHTiles)
        focusWindow(13)
        await run("save-view 3")
        for id: UInt32 in 12 ... 14 { Window.get(byId: id)!.closeAxWindow() }
        let ghostty = Window.get(byId: 11)!
        workspace.setCamera(ghostty)
        focusWindow(11)

        await run("goto-view 3")
        assertEquals(beeps, 1)
        assertTrue(workspace.cameraRoot === ghostty)

        await run("goto-view 4") // never saved
        assertEquals(beeps, 2)
        assertTrue(workspace.cameraRoot === ghostty)
    }

    func testCorruptViewsEntryDropsOnlyThatEntry() throws {
        let view = SavedView(path: [.everything, .windows([1, 2])], windowId: 1, bundleId: "app", titleHash: nil)
        let valid = try XCTUnwrap(String(data: try JSONEncoder().encode(view), encoding: .utf8))
        let json = """
            {"dontArrange": ["kept"], "views": {
                "main": {"1": \(valid), "2": {"path": [{"kind": "spiral", "windowIds": [3]}], "windowId": 3}, "3": 42},
                "right": "not a dictionary",
                "left": {"9": \(valid)}
            }}
            """
        let state = try JSONDecoder().decode(StateStore.State.self, from: Data(json.utf8))
        assertEquals(state.views, ["main": ["1": view], "left": ["9": view]])
        assertEquals(state.dontArrange, ["kept"])
    }

    func testRectViewRoundTripsAsTheSameFrame() async throws {
        setUpFixture()
        let frame = CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5) // Obsidian | Missive
        workspace.setCamera(rect: frame)
        focusWindow(13)
        await run("save-view 5")
        assertEquals(StateStore.shared.state.views.values.first?["5"]?.path, [.rect(frame)])

        await run("zoom-reset")
        focusWindow(11)
        await run("goto-view 5")
        assertNil(workspace.cameraRoot)
        assertEquals(workspace.cameraRect, frame)
        assertEquals(focus.windowOrNil?.windowId, 13)
        assertEquals(beeps, 0)
        await run("zoom-back")
        assertNil(workspace.cameraRect)

        // The rect kind survives the state file; an unknown kind next to it drops only its own entry
        let rectView = SavedView(path: [.rect(frame)], windowId: 13, bundleId: "app", titleHash: nil)
        let valid = try XCTUnwrap(String(data: try JSONEncoder().encode(rectView), encoding: .utf8))
        assertTrue(valid.contains(#""kind":"rect""#))
        let json = """
            {"views": {"main": {"5": \(valid), "6": {"path": [{"kind": "spiral"}], "windowId": 3}}}}
            """
        let state = try JSONDecoder().decode(StateStore.State.self, from: Data(json.utf8))
        assertEquals(state.views, ["main": ["5": rectView]])
    }

    func testViewsArePerDisplay() async {
        let right = RightMonitor()
        gcMonitors([mainMonitor, right])
        let left = mainMonitor.activeWorkspace
        let other = right.activeWorkspace
        assertTrue(left !== other)
        viewDisplayKey = { $0 === other ? right.name : mainMonitor.name }
        TestWindow.new(id: 1, parent: left.rootTilingContainer)
        TestWindow.new(id: 2, parent: left.rootTilingContainer)
        TestWindow.new(id: 3, parent: other.rootTilingContainer)
        TestWindow.new(id: 4, parent: other.rootTilingContainer)

        focusWindow(1)
        left.setCamera(Window.get(byId: 1))
        await run("save-view 1")
        focusWindow(3)
        other.setCamera(Window.get(byId: 3))
        await run("save-view 1")
        assertEquals(StateStore.shared.state.views.count, 2)
        assertEquals(StateStore.shared.state.views["right"]?["1"]?.windowId, 3)

        left.setCamera(nil)
        other.setCamera(nil)
        focusWindow(2)
        await run("goto-view 1")
        assertTrue(left.cameraRoot === Window.get(byId: 1))
        assertNil(other.cameraRoot)

        focusWindow(4)
        await run("goto-view 1")
        assertTrue(other.cameraRoot === Window.get(byId: 3))
        assertEquals(focus.windowOrNil?.windowId, 3)
    }
}
