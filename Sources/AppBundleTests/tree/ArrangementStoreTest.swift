@testable import AppBundle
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
final class ArrangementStoreTest: XCTestCase {
    private var workspace: Workspace!
    private var url: URL!
    private var stateStore: StateStore!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = focus.workspace
        url = FileManager.default.temporaryDirectory.appending(path: "ArrangementStoreTest-\(UUID()).json")
        stateStore = StateStore(url: url)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url)
    }

    private func save(_ arrangement: FrozenWorkspaceArrangement) {
        stateStore.update { $0.arrangements = ["display": arrangement] }
        stateStore.flush()
    }

    private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Rect {
        Rect(topLeftX: x, topLeftY: y, width: w, height: h)
    }

    private func store() -> ArrangementStore {
        let stateStore = stateStore
        return ArrangementStore(displayKey: { _ in "display" }, debounce: .seconds(3600)) { stateStore }
    }

    /// root h [1, Desktop [2], v [3, 4]]
    private func arrange() {
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root, adaptiveWeight: 2)
        let desktop = workspace.desktop
        desktop.bind(to: root, adaptiveWeight: 3, index: INDEX_BIND_LAST)
        TestWindow.new(id: 2, parent: desktop, rect: r(1200, 100, 300, 200)).floatPlacement =
            FloatPlacement(x: 0.25, y: 0.125, width: 0.5, height: 0.375)
        let column = TilingContainer(parent: root, adaptiveWeight: 1, .v, .tiles, index: INDEX_BIND_LAST)
        TestWindow.new(id: 3, parent: column, adaptiveWeight: 1)
        TestWindow.new(id: 4, parent: column, adaptiveWeight: 4)
    }

    /// What a fresh launch sees: every window floats on a lone Desktop
    private func firstRun() {
        for window in workspace.allLeafWindowsRecursive {
            window.bindAsFloat(to: workspace, at: r(100, 100, 400, 300))
        }
        workspace.normalizeContainers()
        assertTrue(workspace.rootTilingContainer.children.singleOrNil() === workspace.desktop)
    }

    func testRoundTrip() async throws {
        stateStore.update { $0.dontArrange = ["com.example.keep"] }
        arrange()
        let before = FrozenTreeNode(workspace.rootTilingContainer)
        let saving = store()
        saving.scheduleSave(monitors: [mainMonitor])
        saving.flush()
        stateStore.flush()

        let reread = StateStore(url: url)
        assertEquals(reread.state.dontArrange, ["com.example.keep"])
        let saved = try XCTUnwrap(reread.state.arrangements["display"])
        assertEquals(try JSONDecoder().decode(FrozenWorkspaceArrangement.self, from: JSONEncoder().encode(saved)), saved)

        firstRun()
        stateStore = reread
        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        assertEquals(FrozenTreeNode(workspace.rootTilingContainer), before)
    }

    func testStateHasNoTitles() throws {
        arrange()
        save(FrozenWorkspaceArrangement(workspace, titleHashes: [1: try XCTUnwrap(titleHash("Q3 layoffs.docx"))]))
        let json = try String(contentsOf: url, encoding: .utf8)
        assertTrue(json.contains("titleHash"))
        assertFalse(json.contains("layoffs"))
        assertFalse(json.contains("TestWindow"))
    }

    func testRestoreMatchesByWindowId() async throws {
        arrange()
        save(FrozenWorkspaceArrangement(workspace, titleHashes: [:]))
        firstRun()

        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1), .desktop([.window(2)]), .v_tiles([.window(3), .window(4)])])]))
        assertEquals(Window.get(byId: 2)?.floatPlacement, FloatPlacement(x: 0.25, y: 0.125, width: 0.5, height: 0.375))
    }

    func testRestoreMatchesByBundleAndTitle() async throws {
        arrange()
        // After a reboot the ids are new; the titles are what the new windows report
        let titleHashes = Dictionary(uniqueKeysWithValues: [UInt32](1 ... 4).map { ($0, titleHash("TestWindow(\($0 + 10))")!) })
        save(FrozenWorkspaceArrangement(workspace, titleHashes: titleHashes))
        for window in workspace.allLeafWindowsRecursive { window.unbindFromParent() }
        workspace.normalizeContainers()
        for id: UInt32 in [11, 12, 13, 14] {
            TestWindow.new(id: id, parent: workspace.desktop).placeFloat(at: r(100, 100, 400, 300))
        }

        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(11), .desktop([.window(12)]), .v_tiles([.window(13), .window(14)])])]))
        assertEquals(Window.get(byId: 12)?.floatPlacement, FloatPlacement(x: 0.25, y: 0.125, width: 0.5, height: 0.375))
    }

    func testUnmatchedWindowsFloat() async throws {
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        TestWindow.new(id: 9, parent: root) // gone by the next launch
        workspace.desktop.bind(to: root, adaptiveWeight: 2, index: INDEX_BIND_LAST)
        save(FrozenWorkspaceArrangement(workspace, titleHashes: [:]))
        Window.get(byId: 9)?.unbindFromParent()
        firstRun()
        let stray = r(1100, 200, 600, 400) // inside the Desktop's two thirds after the restore
        let newcomer = TestWindow.new(id: 5, parent: workspace.desktop, rect: stray)
        newcomer.placeFloat(at: stray)

        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1), .desktop([.window(5)])])]))
        try await workspace.layoutWorkspace()
        let rect = try await newcomer.getAxRect(.cancellable)
        assertEquals(rect, stray)
    }

    func testDisplaysNotSeenFor90DaysAreDropped() async throws {
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        workspace.desktop.bind(to: workspace.rootTilingContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        let old = Date(timeIntervalSinceNow: -91 * 24 * 60 * 60)
        let recent = Date(timeIntervalSinceNow: -89 * 24 * 60 * 60)
        stateStore.update {
            $0.arrangements = [
                "stale": FrozenWorkspaceArrangement(workspace, titleHashes: [:], savedAt: old),
                "away": FrozenWorkspaceArrangement(workspace, titleHashes: [:], savedAt: recent),
            ]
        }
        firstRun()

        let store = store()
        try await store.restore(monitors: [mainMonitor])
        store.scheduleSave(monitors: [mainMonitor])
        store.flush()
        assertEquals(Set(stateStore.state.arrangements.keys), ["away", "display"])
    }

    func testHiddenDesktopComesBackShownAndUnmatchedWindowsStay() async throws {
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        workspace.desktop.bind(to: workspace.rootTilingContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        assertTrue(workspace.hideDesktop())
        save(FrozenWorkspaceArrangement(workspace, titleHashes: [:]))
        Window.get(byId: 1)?.unbindFromParent() // gone by the next launch
        workspace.showDesktop()
        workspace.normalizeContainers()
        let stray = r(300, 200, 600, 400)
        let newcomer = TestWindow.new(id: 5, parent: workspace.desktop, rect: stray)
        newcomer.placeFloat(at: stray)

        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        assertFalse(workspace.desktop.isHidden)
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.desktop([.window(5)])])]))
        try await workspace.layoutWorkspace()
        let rect = try await newcomer.getAxRect(.cancellable)
        assertEquals(rect, stray)
    }

    func testNewestEntryWinsAWindowInTwoEntries() async throws {
        let right = RightMonitor()
        gcMonitors([mainMonitor, right])
        defer { gcMonitors([mainMonitor]) }
        let other = right.activeWorkspace

        // Older: window 1 floated on the right display, before that display was unplugged
        TestWindow.new(id: 1, parent: other.desktop).placeFloat(at: r(2000, 100, 400, 300))
        let older = FrozenWorkspaceArrangement(other, titleHashes: [:], savedAt: Date(timeIntervalSinceNow: -3600))
        // Newer: window 1 then docked on the main display
        Window.get(byId: 1)?.bind(to: workspace.rootTilingContainer, adaptiveWeight: 1, index: 0)
        workspace.desktop.bind(to: workspace.rootTilingContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        let newer = FrozenWorkspaceArrangement(workspace, titleHashes: [:])
        stateStore.update { $0.arrangements = [mainMonitor.name: newer, right.name: older] }
        Window.get(byId: 1)?.bindAsFloat(to: other, at: r(2000, 100, 400, 300))
        workspace.normalizeContainers()

        let stateStore = stateStore
        // Main first: the right display's older entry, restored last, must not take window 1 back
        try await ArrangementStore(displayKey: { $0.name }, debounce: .seconds(3600)) { stateStore }
            .restore(monitors: [mainMonitor, right])
        workspace.normalizeContainers()
        other.normalizeContainers()
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(1), .desktop([])])]))
        assertEquals(other.floats, [])
    }

    /// The file itself is StateStore's (L6): a corrupt one reads as empty, and restore changes nothing
    func testCorruptFileIgnored() async throws {
        try Data("{\"arrangements\": {\"display\": {\"root\": 42".utf8).write(to: url)
        stateStore = StateStore(url: url)
        TestWindow.new(id: 1, parent: workspace.desktop).placeFloat(at: r(100, 100, 400, 300))
        let before = workspace.layoutDescription
        try await store().restore(monitors: [mainMonitor])
        assertEquals(workspace.layoutDescription, before)

        let saving = store() // the next save replaces the corrupt file
        saving.scheduleSave(monitors: [mainMonitor])
        saving.flush()
        stateStore.flush()
        assertNotNil(StateStore(url: url).state.arrangements["display"])
    }
}
