@testable import AppBundle
import Common
import XCTest

/// The tab drop (plan v0.5, film 0:13-0:18) in the drop planner and the live drop ops alike
@MainActor
final class TabDropPlannerTest: XCTestCase {
    private var workspace: Workspace!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = focus.workspace
    }

    @discardableResult
    private func float(_ id: UInt32, _ rect: Rect) -> TestWindow {
        let window = TestWindow.new(id: id, parent: workspace.desktop, rect: rect)
        window.placeFloat(at: rect)
        return window
    }

    /// root h [31, 32, Desktop {21, 22}], a third each
    private func docks() async throws {
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 31, parent: root)
        TestWindow.new(id: 32, parent: root)
        _ = workspace.desktop
        float(21, Rect(topLeftX: 1300, topLeftY: 100, width: 400, height: 300))
        float(22, Rect(topLeftX: 1350, topLeftY: 500, width: 500, height: 400))
        try await workspace.layoutWorkspace()
    }

    private func plan(_ dragged: UInt32, _ zone: DropZone, floatFrame: Rect? = nil) -> DropPlanner.Plan {
        DropPlanner.plan(
            FrozenTreeNode(workspace.rootTilingContainer),
            camera: workspace.cameraRoot.map(DropPlanner.NodeRef.init),
            layoutSize: workspace.layoutRect.size,
            dragged: dragged,
            zone: zone,
            floatFrame: floatFrame,
            normalization: .current,
            floatArea: workspace.floatArea(of:),
        )
    }

    private func drop(_ dragged: UInt32, _ zone: DropZone, floatFrame: Rect? = nil) -> FrozenTreeNode {
        applyDrop(zone, window: Window.get(byId: dragged).orDie(), workspace: workspace, floatFrame: floatFrame)
        workspace.normalizeContainers()
        return FrozenTreeNode(workspace.rootTilingContainer)
    }

    private func frames(_ plan: DropPlanner.Plan) -> [UInt32: Rect] { workspace.geometry(of: plan.camera).windowFrames }

    /// The planner knows a tab group's active tab exactly; above that it only knows the top child (`DropPlanner`)
    private func tabsMruOnly(_ node: FrozenTreeNode) -> FrozenTreeNode {
        switch node {
            case .window: node
            case .container(let c): .container(tabsMruOnly(c))
            case .desktop(let d): .desktop(FrozenDesktop(weight: d.weight, floats: d.floats, groups: d.groups.map(tabsMruOnly)))
        }
    }

    private func tabsMruOnly(_ c: FrozenContainer) -> FrozenContainer {
        FrozenContainer(
            children: c.children.map(tabsMruOnly),
            layout: c.layout,
            orientation: c.orientation,
            weight: c.weight,
            mostRecentChildIndex: c.layout == .tabs ? c.mostRecentChildIndex : nil,
            placement: c.placement,
        )
    }

    func testMiddleDropMakesANewGroupInTheTargetsSlot() async throws {
        try await docks()
        let target = workspace.layoutGeometry.windowFrames[32].orDie()
        let plan = plan(21, .tab(targetWindowId: 32))
        guard case .container(let root) = plan.root, case .container(let group) = root.children[1] else { return XCTFail("\(plan.root)") }
        assertEquals(group.layout, .tabs)
        assertEquals(group.children.map(\.windowIds), [[32], [21]])
        assertEquals(group.mostRecentChildIndex, 1) // the dropped window is active (`kit:zs`)
        assertEquals(group.weight, 640)
        let frames = frames(plan)
        assertEquals(frames[21], TabGeometry.contentRect(group: target))
        assertEquals(frames[32], TabGeometry.contentRect(group: target))
        assertEquals(frames[31], workspace.layoutGeometry.windowFrames[31])
        assertEquals(tabsMruOnly(drop(21, .tab(targetWindowId: 32))), tabsMruOnly(plan.root))
    }

    func testDropOnAGroupAppendsAndBecomesActive() async throws {
        try await docks()
        _ = drop(21, .tab(targetWindowId: 32))
        try await workspace.layoutWorkspace()
        let plan = plan(22, .tab(targetWindowId: 21))
        guard case .container(let root) = plan.root, case .container(let group) = root.children[1] else { return XCTFail("\(plan.root)") }
        assertEquals(group.children.map(\.windowIds), [[32], [21], [22]])
        assertEquals(group.mostRecentChildIndex, 2)
        assertEquals(tabsMruOnly(drop(22, .tab(targetWindowId: 21))), tabsMruOnly(plan.root))
        assertTrue(Window.get(byId: 22)?.tabGroup?.mostRecentChild === Window.get(byId: 22))
    }

    /// Groups move as one unit: every drop of a grouped window, planned and live
    func testPlannerMatchesApplyDropForTabsAndGroups() async throws {
        let floatFrame = Rect(topLeftX: 1400, topLeftY: 200, width: 300, height: 250)
        var zones: [DropZone] = [.float, .none, .tab(targetWindowId: 31), .tab(targetWindowId: 32), .tab(targetWindowId: 21), .tab(targetWindowId: 22)]
        zones += CardinalDirection.allCases.flatMap { [DropZone.dockRoot(side: $0), .split(target: .window(31), side: $0), .split(target: .window(32), side: $0), .split(target: .desktop, side: $0)] }
        var count = 0
        for fixture in ["docked", "floating"] {
            for dragged: UInt32 in [31, 32, 21, 22] {
                for zone in zones {
                    setUpWorkspacesForTests()
                    workspace = focus.workspace
                    try await docks()
                    if fixture == "docked" {
                        _ = drop(22, .tab(targetWindowId: 32)) // root h [31, tabs [32, 22], Desktop {21}]
                    } else {
                        _ = drop(22, .tab(targetWindowId: 21)) // root h [31, 32, Desktop {tabs [21, 22]}]
                    }
                    try await workspace.layoutWorkspace()
                    let window = Window.get(byId: dragged).orDie()
                    let effective = zone.forDragged(isFloat: window.isFloatingSubject)
                    let planned = plan(dragged, effective, floatFrame: floatFrame)
                    let live = drop(dragged, effective, floatFrame: floatFrame)
                    XCTAssertEqual(tabsMruOnly(planned.root), tabsMruOnly(live), "\(fixture), drag \(dragged), \(effective)")
                    count += 1
                }
            }
        }
        XCTAssertGreaterThan(count, 100)
    }

    func testFloatOnFloatFormsAFloatingGroup() async throws {
        float(21, Rect(topLeftX: 100, topLeftY: 100, width: 600, height: 400))
        let target = float(22, Rect(topLeftX: 900, topLeftY: 300, width: 800, height: 600))
        try await workspace.layoutWorkspace()
        // Over a float's middle, after the dwell, a tab drop; its edge band is still the Desktop's
        let scene = DragSession.liveScene(CGPoint(x: 1300, y: 600), 21).orDie()
        assertEquals(DropZoneResolver.region(at: CGPoint(x: 1300, y: 600), in: scene), .windowMiddle(windowId: 22))
        assertEquals(DropZoneResolver.region(at: CGPoint(x: 920, y: 600), in: scene), .desktop)
        assertEquals(DropZoneResolver.zone(for: .windowMiddle(windowId: 22), dwell: .milliseconds(400)), .tab(targetWindowId: 22))

        let placement = target.floatPlacement
        let plan = plan(21, .tab(targetWindowId: 22))
        guard case .container(let root) = plan.root, case .desktop(let desktop) = root.children.first else { return XCTFail("\(plan.root)") }
        assertEquals(desktop.floats.map(\.id), [])
        assertEquals(desktop.groups.map { $0.children.flatMap(\.windowIds) }, [[22, 21]])
        assertEquals(desktop.groups.first?.placement, placement) // the target lends the group its placement
        let content = TabGeometry.contentRect(group: Rect(topLeftX: 900, topLeftY: 300, width: 800, height: 600))
        assertTrue(frames(plan)[21].orDie().isClose(to: content, tolerance: 0.01))
        assertEquals(tabsMruOnly(drop(21, .tab(targetWindowId: 22))), tabsMruOnly(plan.root))
        assertTrue(Window.get(byId: 21)?.tabGroup?.isFloatingGroup == true)
        assertTrue(Window.get(byId: 21)?.isFloatingSubject == true)
    }
}
