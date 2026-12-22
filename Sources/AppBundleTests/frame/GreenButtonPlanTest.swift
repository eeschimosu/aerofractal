@testable import AppBundle
import Common
import XCTest

@MainActor
final class GreenButtonPlanTest: XCTestCase {
    private var workspace: Workspace!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
        // 11 | Desktop[21], the float near the right edge
        TestWindow.new(id: 11, parent: workspace.rootTilingContainer)
        let floatRect = Rect(topLeftX: 1500, topLeftY: 200, width: 300, height: 400)
        TestWindow.new(id: 21, parent: workspace.desktop, rect: floatRect).placeFloat(at: floatRect)
        assertTrue(Window.get(byId: 11)!.focusWindow())
        try await workspace.layoutWorkspace()
        GreenButtonController.shared.relayout = {}
    }

    override func tearDown() async throws {
        GreenButtonController.shared.relayout = {
            scheduleCancellableCompleteRefreshSession(.globalObserver("greenButton"), optimisticallyPreLayoutWorkspaces: true)
        }
    }

    func testDockedFloatsAtItsRect() throws {
        let window = Window.get(byId: 11)!
        let rect = try XCTUnwrap(window.lastAppliedLayoutPhysicalRect)
        let plan = try XCTUnwrap(GreenButtonPlan.zone(for: window, in: workspace))
        assertEquals(plan.zone, .float)
        assertEquals(plan.floatFrame, rect)
        assertTrue(GreenButtonController.shared.toggle(window, in: workspace))
        assertTrue(window.parent === workspace.desktop)
        assertNotNil(window.floatPlacement)
        assertEquals(workspace.desktop.floats.map(\.windowId).sorted(), [11, 21])
    }

    func testFloatDocksAtNearestEdge() throws {
        let float = Window.get(byId: 21)!
        let plan = try XCTUnwrap(GreenButtonPlan.zone(for: float, in: workspace))
        assertEquals(plan.zone, .dockRoot(side: .right))
        let screen = Rect(topLeftX: 0, topLeftY: 0, width: 1000, height: 800)
        assertEquals(GreenButtonPlan.nearestEdge(of: CGPoint(x: 100, y: 400), in: screen), .left)
        assertEquals(GreenButtonPlan.nearestEdge(of: CGPoint(x: 500, y: 790), in: screen), .down)
        assertEquals(GreenButtonPlan.nearestEdge(of: CGPoint(x: 480, y: 20), in: screen), .up)
        assertTrue(GreenButtonController.shared.toggle(float, in: workspace))
        assertTrue(float.parent === workspace.rootTilingContainer)
        assertTrue(workspace.rootTilingContainer.children.last === float) // the right edge: last in the row
        assertEquals(workspace.desktop.floats, [])
    }

    /// A tab's green button, and the strip's green control, float and dock the whole group as one node
    func testGroupFloatsAndDocksAsOneNode() async throws {
        let root = workspace.rootTilingContainer
        let group = TilingContainer(parent: root, adaptiveWeight: 1, .h, .tabs, index: INDEX_BIND_LAST)
        let tab31 = TestWindow.new(id: 31, parent: group)
        TestWindow.new(id: 32, parent: group)
        tab31.markAsMostRecentChild()
        try await workspace.layoutWorkspace()
        let content = try XCTUnwrap(tab31.lastAppliedLayoutPhysicalRect)

        assertEquals(GreenButtonPlan.zone(for: tab31, in: workspace)?.zone, .float)
        assertTrue(TabActions.toggleDock(group))
        assertTrue(group.parent === workspace.desktop)
        assertEquals(group.children.map { ($0 as? Window)?.windowId }, [31, 32])
        assertNotNil(group.floatPlacement)
        try await workspace.layoutWorkspace()
        assertEquals(tab31.lastAppliedLayoutPhysicalRect?.width, content.width) // the group floats at its own rect
        guard case .dockRoot = GreenButtonPlan.zone(for: tab31, in: workspace)?.zone else { return XCTFail("a floating group docks") }
        assertTrue(TabActions.toggleDock(group))
        assertTrue(group.parent === root)
        assertEquals(group.layout, .tabs)
        assertEquals(group.children.count, 2)
    }
}
