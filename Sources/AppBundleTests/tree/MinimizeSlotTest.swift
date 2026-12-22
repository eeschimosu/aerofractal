@testable import AppBundle
import Common
import XCTest

/// Plan §7: minimize remembers the slot, the neighbours take the space, restore returns to it
@MainActor
final class MinimizeSlotTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    override func tearDown() async throws {
        for window in macosMinimizedWindowsContainer.children { window.unbindFromParent() }
    }

    private func minimize(_ window: Window) async -> RestoreSlot? {
        await window.leaveLayout(to: macosMinimizedWindowsContainer)
        guard case .macos(_, let slot) = window.layoutReason else { return nil }
        return slot
    }

    private func restore(_ window: Window, _ workspace: Workspace) async throws {
        guard case .macos(let kind, let slot) = window.layoutReason else { return XCTFail("not minimized") }
        try await exitMacOsNativeUnconventionalState(window: window, prevParentKind: kind, slot: slot, workspace: workspace, .nonCancellable)
    }

    func testRestoreReturnsToSameSlot() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let a = TestWindow.new(id: 1, parent: root)
        let b = TestWindow.new(id: 2, parent: root)
        let c = TestWindow.new(id: 3, parent: root)
        check(b.focusWindow())
        try await workspace.layoutWorkspace()
        let third = b.getWeight(.h)

        let slot = await minimize(b)
        assertTrue(slot?.parent === root)
        assertEquals(slot?.index, 1)
        assertEquals(slot?.leftNeighbourId, 1)
        assertEquals(slot?.rightNeighbourId, 3)
        assertTrue(b.parent === macosMinimizedWindowsContainer)
        try await workspace.layoutWorkspace()
        // The neighbours take the space meanwhile
        assertEquals(a.getWeight(.h), third * 3 / 2)

        try await restore(b, workspace)
        try await workspace.layoutWorkspace()
        assertEquals(b.layoutReason, .standard)
        assertTrue(b.parent === root)
        assertEquals(b.ownIndex, 1)
        // Same weight, and the siblings gave theirs back
        for window in [a, b, c] { assertEquals(window.getWeight(.h).rounded(), third.rounded()) }
    }

    func testRestoreBesideNeighbourWhenParentGone() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        let b = TestWindow.new(id: 2, parent: column)
        let c = TestWindow.new(id: 3, parent: column)
        check(c.focusWindow())
        try await workspace.layoutWorkspace()

        let slot = await minimize(c)
        assertEquals(slot?.leftNeighbourId, 2)
        // The column goes away: Ghostty moves to the root
        b.bind(to: root, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
        column.unbindFromParent()
        try await workspace.layoutWorkspace()
        let bWeight = b.getWeight(.h)

        try await restore(c, workspace)
        assertTrue(c.parent === root)
        assertEquals(c.ownIndex, b.ownIndex.map { $0 + 1 }) // the same side: after its left neighbour
        assertEquals(b.getWeight(.h), bWeight / 2)
        assertEquals(c.getWeight(.h), bWeight / 2)
    }

    func testRestoreFloatsWhenSlotGone() async throws {
        let workspace = Workspace.get(byName: "1")
        let root = workspace.rootTilingContainer
        let a = TestWindow.new(id: 1, parent: root)
        let column = TilingContainer.newVTiles(parent: root, adaptiveWeight: 1)
        let b = TestWindow.new(id: 2, parent: column)
        check(b.focusWindow())
        try await workspace.layoutWorkspace()

        let slot = await minimize(b)
        assertNil(slot?.leftNeighbourId)
        assertNil(slot?.rightNeighbourId)
        column.unbindFromParent()

        try await restore(b, workspace)
        assertTrue(b.isFloating)
        assertTrue(b.parent === workspace.desktop)
        assertTrue(a.parent === root)
    }

    func testFloatRestoresItsPlacement() async throws {
        let workspace = Workspace.get(byName: "1")
        let frame = Rect(topLeftX: 200, topLeftY: 150, width: 640, height: 480)
        let float = TestWindow.new(id: 5, parent: workspace.desktop, rect: frame)
        check(float.focusWindow())

        let slot = await minimize(float)
        assertEquals(slot?.floatRect, frame)
        assertNil(slot?.weight)
        float.setAxFrame(CGPoint(x: 0, y: 900), CGSize(width: 100, height: 40)) // macOS shrinks it into the Dock

        try await restore(float, workspace)
        assertTrue(float.parent === workspace.desktop)
        assertEquals(try await float.getAxRect(.nonCancellable), frame)
    }

    func testFloatLeavingForMacosFullscreenRestoresItsLayoutFrame() async throws {
        let workspace = Workspace.get(byName: "1")
        let frame = Rect(topLeftX: 200, topLeftY: 150, width: 640, height: 480)
        let float = TestWindow.new(id: 5, parent: workspace.desktop, rect: frame)
        float.lastAppliedLayoutPhysicalRect = frame
        check(float.focusWindow())
        // The green button: by the time normalization sees it, AX already reports the full-screen frame
        let screen = workspace.workspaceMonitor.rect
        float.setAxFrame(screen.topLeftCorner, screen.size)

        await float.leaveLayout(to: workspace.macOsNativeFullscreenWindowsContainer)
        guard case .macos(_, let slot) = float.layoutReason else { return XCTFail("not in full screen") }
        assertEquals(slot?.floatRect, frame)

        try await restore(float, workspace)
        assertTrue(float.parent === workspace.desktop)
        assertEquals(try await float.getAxRect(.nonCancellable), frame)
        for window in workspace.macOsNativeFullscreenWindowsContainer.children { window.unbindFromParent() }
    }
}
