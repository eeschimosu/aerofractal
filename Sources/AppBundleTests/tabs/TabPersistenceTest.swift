@testable import AppBundle
import Common
import XCTest

/// Tab groups survive a restart (plan §7, v0.5): docked and floating, with the active tab and the group's placement
@MainActor
final class TabPersistenceTest: XCTestCase {
    private var workspace: Workspace!
    private var url: URL!
    private var stateStore: StateStore!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = focus.workspace
        url = FileManager.default.temporaryDirectory.appending(path: "TabPersistenceTest-\(UUID()).json")
        stateStore = StateStore(url: url)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url)
    }

    private func store() -> ArrangementStore {
        let stateStore = stateStore
        return ArrangementStore(displayKey: { _ in "display" }, debounce: .seconds(3600)) { stateStore }
    }

    /// Saves, rereads the file, lets every window float as at a fresh launch, restores
    private func roundTrip() async throws -> FrozenWorkspaceArrangement {
        let saving = store()
        saving.scheduleSave(monitors: [mainMonitor])
        saving.flush()
        stateStore.flush()
        let reread = StateStore(url: url)
        let saved = try XCTUnwrap(reread.state.arrangements["display"])
        assertEquals(try JSONDecoder().decode(FrozenWorkspaceArrangement.self, from: JSONEncoder().encode(saved)), saved)

        for window in workspace.allLeafWindowsRecursive {
            window.bindAsFloat(to: workspace, at: Rect(topLeftX: 100, topLeftY: 100, width: 400, height: 300))
        }
        workspace.normalizeContainers()
        assertTrue(workspace.rootTilingContainer.children.singleOrNil() === workspace.desktop)

        stateStore = reread
        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        return saved
    }

    func testDockedGroupRoundTrips() async throws {
        // root h [1, tabs [2, 3] with 2 active, Desktop]
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root, adaptiveWeight: 2)
        let group = TilingContainer(parent: root, adaptiveWeight: 3, .v, .tabs, index: INDEX_BIND_LAST)
        let tab2 = TestWindow.new(id: 2, parent: group)
        TestWindow.new(id: 3, parent: group)
        workspace.desktop.bind(to: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        tab2.markAsMostRecentChild()
        let before = FrozenTreeNode(workspace.rootTilingContainer)

        let saved = try await roundTrip()
        assertEquals(saved.root.children.compactMap { if case .container(let c) = $0 { c.layout } else { nil } }, ["tabs"])
        assertEquals(FrozenTreeNode(workspace.rootTilingContainer).withoutRootMru, before.withoutRootMru)
        assertTrue(Window.get(byId: 2)?.tabGroup?.mostRecentChild === Window.get(byId: 2))
        assertEquals(workspace.windowsToPark.map(\.windowId), [3])
    }

    func testFloatingGroupRoundTripsWithItsPlacement() async throws {
        // root h [1, Desktop {5, tabs [6, 7] with 6 active}]
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        let desktop = workspace.desktop
        TestWindow.new(id: 5, parent: desktop).floatPlacement = FloatPlacement(x: 0.1, y: 0.1, width: 0.3, height: 0.3)
        let group = TilingContainer(parent: desktop, adaptiveWeight: WEIGHT_AUTO, .h, .tabs, index: INDEX_BIND_LAST)
        let tab6 = TestWindow.new(id: 6, parent: group)
        TestWindow.new(id: 7, parent: group)
        group.floatPlacement = FloatPlacement(x: 0.4, y: 0.2, width: 0.5, height: 0.6)
        tab6.markAsMostRecentChild()
        let before = FrozenTreeNode(workspace.rootTilingContainer)

        let saved = try await roundTrip()
        guard case .desktop(let savedDesktop) = saved.root.children.last else { return XCTFail("no Desktop saved") }
        assertEquals(savedDesktop.groups?.first?.placement, [0.4, 0.2, 0.5, 0.6])
        assertEquals(savedDesktop.groups?.first?.active, 6)
        assertEquals(FrozenTreeNode(workspace.rootTilingContainer).withoutRootMru, before.withoutRootMru)
        let restored = try XCTUnwrap(workspace.desktop.floatGroups.singleOrNil())
        assertEquals(restored.floatPlacement, FloatPlacement(x: 0.4, y: 0.2, width: 0.5, height: 0.6))
        assertTrue(restored.mostRecentChild === Window.get(byId: 6))
    }

    /// A state file written by v0.4 has no `groups`, no container `placement` and no `active`: it restores as before
    func testV04StateFileRestoresTheSameArrangement() async throws {
        // root h [1, Desktop {2}, v [3, 4]]
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root, adaptiveWeight: 2)
        let desktop = workspace.desktop
        desktop.bind(to: root, adaptiveWeight: 3, index: INDEX_BIND_LAST)
        TestWindow.new(id: 2, parent: desktop).floatPlacement = FloatPlacement(x: 0.25, y: 0.125, width: 0.5, height: 0.375)
        let column = TilingContainer(parent: root, adaptiveWeight: 1, .v, .tiles, index: INDEX_BIND_LAST)
        TestWindow.new(id: 3, parent: column)
        TestWindow.new(id: 4, parent: column, adaptiveWeight: 4)
        let before = FrozenTreeNode(workspace.rootTilingContainer)
        let saving = store()
        saving.scheduleSave(monitors: [mainMonitor])
        saving.flush()
        stateStore.flush()

        // Rewrite the file in v0.4's shape: drop every key v0.5 added
        func v04(_ value: Any) -> Any {
            if let array = value as? [Any] { return array.map(v04) }
            guard let dict = value as? [String: Any] else { return value }
            let isContainer = dict["layout"] != nil
            return dict.filter { key, _ in key != "groups" && key != "active" && !(isContainer && key == "placement") }.mapValues(v04)
        }
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        try JSONSerialization.data(withJSONObject: v04(json)).write(to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        assertFalse(text.contains("\"groups\"") || text.contains("\"active\""))

        for window in workspace.allLeafWindowsRecursive {
            window.bindAsFloat(to: workspace, at: Rect(topLeftX: 100, topLeftY: 100, width: 400, height: 300))
        }
        workspace.normalizeContainers()
        stateStore = StateStore(url: url)
        assertNotNil(stateStore.state.arrangements["display"])
        try await store().restore(monitors: [mainMonitor])
        workspace.normalizeContainers()
        assertEquals(FrozenTreeNode(workspace.rootTilingContainer).withoutRootMru, before.withoutRootMru)
        assertEquals(Window.get(byId: 2)?.floatPlacement, FloatPlacement(x: 0.25, y: 0.125, width: 0.5, height: 0.375))
    }
}

extension FrozenTreeNode {
    /// Restore order decides the MRU of ordinary containers; a tab group's active tab is saved
    fileprivate var withoutRootMru: FrozenTreeNode {
        switch self {
            case .window: self
            case .container(let c): .container(c.withoutRootMru)
            case .desktop(let d): .desktop(FrozenDesktop(weight: d.weight, floats: d.floats, groups: d.groups.map(\.withoutRootMru)))
        }
    }
}

extension FrozenContainer {
    fileprivate var withoutRootMru: FrozenContainer {
        FrozenContainer(
            children: children.map(\.withoutRootMru),
            layout: layout,
            orientation: orientation,
            weight: weight,
            mostRecentChildIndex: layout == .tabs ? mostRecentChildIndex : nil,
            placement: placement,
        )
    }
}
