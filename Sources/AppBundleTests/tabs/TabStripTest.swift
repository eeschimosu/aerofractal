@testable import AppBundle
import Common
import XCTest

/// The strip's actions on the tree (plan v0.5): click, tear-off, and a group of one dissolving
@MainActor
final class TabStripTest: XCTestCase {
    private var workspace: Workspace!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = focus.workspace
    }

    private func tree() -> [String] {
        let app = " " + (TestApp.shared.name ?? "")
        return workspace.treeLines(focusedWindow: nil).map { $0.replacingOccurrences(of: app, with: "") }
    }

    func testClickFocusesTheTabAndKeepsTheCamera() async throws {
        // root h [11, v [tabs [12, 13], 14]], camera on the column
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 11, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        let group = TilingContainer(parent: column, adaptiveWeight: 1, .h, .tabs, index: INDEX_BIND_LAST)
        let tab12 = TestWindow.new(id: 12, parent: group)
        TestWindow.new(id: 13, parent: group)
        TestWindow.new(id: 14, parent: column)
        check(Window.get(byId: 13).orDie().focusWindow())
        workspace.setCamera(column)
        try await workspace.layoutWorkspace()
        assertEquals(group.stripModel(titles: [12: "Inbox"])?.tabs.map(\.title), ["Inbox", TestApp.shared.name ?? ""])

        TabActions.select(tab12)
        assertTrue(group.mostRecentChild === tab12)
        assertTrue(focus.windowOrNil === tab12)
        assertTrue(workspace.cameraRoot === column)
        assertEquals(workspace.windowsToPark.map(\.windowId).sorted(), [11, 13])
        assertEquals(group.stripModel(titles: [:])?.tabs.map(\.isActive), [true, false])
    }

    /// Film 0:21: the tab leaves the strip and floats where it was let go; its old group closes up
    func testTearOffFloatsAndTheDockedGroupDissolves() async throws {
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 11, parent: root)
        let group = TilingContainer(parent: root, adaptiveWeight: 1, .v, .tabs, index: INDEX_BIND_LAST)
        let tab12 = TestWindow.new(id: 12, parent: group)
        TestWindow.new(id: 13, parent: group)
        _ = workspace.desktop
        try await workspace.layoutWorkspace()
        let groupWeight = group.getWeight(.h)

        let rect = Rect(topLeftX: 1400, topLeftY: 300, width: 400, height: 300)
        TabActions.tearOff(tab12, to: rect)
        assertTrue(tab12.parent === workspace.desktop)
        assertEquals(tab12.lastAppliedLayoutPhysicalRect, rect)
        assertNotNil(tab12.floatPlacement)
        workspace.normalizeContainers()
        assertEquals(tree(), [
            "workspace setUpWorkspacesForTests",
            "└ h_tiles",
            "  ├ window 11",
            "  ├ window 13",
            "  └ desktop",
            "    └ window 12",
        ])
        assertEquals(Window.get(byId: 13)?.getWeight(.h), groupWeight) // the last tab takes the group's slot
    }

    func testFloatingGroupOfOneDissolvesKeepingItsPlacement() async throws {
        let desktop = workspace.desktop
        let group = TilingContainer(parent: desktop, adaptiveWeight: WEIGHT_AUTO, .h, .tabs, index: INDEX_BIND_LAST)
        let tab21 = TestWindow.new(id: 21, parent: group)
        let tab22 = TestWindow.new(id: 22, parent: group)
        let groupRect = Rect(topLeftX: 300, topLeftY: 200, width: 800, height: 600)
        group.placeFloat(at: groupRect)
        let placement = group.floatPlacement
        try await workspace.layoutWorkspace()
        assertEquals(try await tab22.getAxRect(.cancellable), TabGeometry.contentRect(group: groupRect))

        TabActions.moveToNewWindow(tab21)
        assertTrue(tab21.parent === desktop)
        workspace.normalizeContainers()
        assertEquals(desktop.floatGroups.count, 0)
        assertTrue(tab22.parent === desktop)
        assertEquals(tab22.floatPlacement, placement)
        try await workspace.layoutWorkspace()
        assertEquals(try await tab22.getAxRect(.cancellable), groupRect) // the last tab takes the whole group rect
    }
}
