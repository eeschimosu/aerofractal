@testable import AppBundle
import Common
import XCTest

/// The share and half rules of plan §3.1 on the 1920 x 1080 test display (layout rect 1920 x 1079, no gaps), and the
/// planner's equivalence with `applyDrop`
@MainActor
final class DropPlannerTest: XCTestCase {
    private var workspace: Workspace!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: "1")
        check(workspace.focusWorkspace())
    }

    // MARK: Fixtures

    @discardableResult
    private func float(_ id: UInt32, _ rect: Rect) -> TestWindow {
        let window = TestWindow.new(id: id, parent: workspace.desktop, rect: rect)
        window.placeFloat(at: rect)
        return window
    }

    /// root[Desktop{21, 22}], as at first run
    private func loneDesktop() async throws {
        float(21, Rect(topLeftX: 100, topLeftY: 100, width: 600, height: 400))
        float(22, Rect(topLeftX: 900, topLeftY: 300, width: 800, height: 600))
        try await workspace.layoutWorkspace()
    }

    /// root(h)[A 31, B 32, Desktop{23}], a third each
    private func twoDocksAndDesktop() async throws {
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 31, parent: root)
        TestWindow.new(id: 32, parent: root)
        _ = workspace.desktop
        float(23, Rect(topLeftX: 1400, topLeftY: 200, width: 400, height: 300))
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

    private func frames(_ plan: DropPlanner.Plan) -> [UInt32: Rect] { workspace.geometry(of: plan.camera).windowFrames }

    private func desktopFrame(_ plan: DropPlanner.Plan) -> Rect {
        workspace.geometry(of: plan.camera).frames[ObjectIdentifier(workspace.desktop)].orDie().physical
    }

    private func assertClose(_ actual: Rect?, _ expected: Rect, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("no rect", file: file, line: line) }
        XCTAssertTrue(actual.isClose(to: expected, tolerance: 0.5), "\(actual) is not \(expected)", file: file, line: line)
    }

    // MARK: Share rules

    /// Film 0:22.25: the first dock beside a lone Desktop takes half
    func testFirstDockBesideLoneDesktopTakesHalf() async throws {
        try await loneDesktop()
        let plan = plan(21, .dockRoot(side: .left))
        let frames = frames(plan)
        assertClose(frames[21], Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1079))
        assertClose(desktopFrame(plan), Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 1079))
        // The float that stays scales with the Desktop (plan §2.2)
        let before = workspace.layoutGeometry.windowFrames[22].orDie()
        assertClose(frames[22], TreeGeometry.transform(before, from: mainMonitor.visibleRect, to: Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 1080)))
        guard case .container(let root) = plan.root else { return XCTFail() }
        assertEquals(root.orientation, .h)
    }

    func testDesktopEdgeHalvesDesktop() async throws {
        try await twoDocksAndDesktop()
        let before = workspace.layoutGeometry.windowFrames
        let plan = plan(23, .split(target: .desktop, side: .right))
        let frames = frames(plan)
        assertClose(frames[31], before[31].orDie())
        assertClose(frames[32], before[32].orDie())
        assertClose(desktopFrame(plan), Rect(topLeftX: 1280, topLeftY: 0, width: 320, height: 1079))
        assertClose(frames[23], Rect(topLeftX: 1600, topLeftY: 0, width: 320, height: 1079))
    }

    /// Film 0:24.5-0:25.25, acceptance step 4: the second dock on the far edge gives thirds, the Desktop in the middle
    func testSecondDockKeepsDesktopBetween() async throws {
        try await loneDesktop()
        applyDrop(.dockRoot(side: .left), window: Window.get(byId: 21).orDie(), workspace: workspace, floatFrame: nil)
        try await workspace.layoutWorkspace()
        let plan = plan(22, .dockRoot(side: .right))
        let frames = frames(plan)
        let desktop = desktopFrame(plan)
        assertClose(frames[22], Rect(topLeftX: 1280, topLeftY: 0, width: 640, height: 1079))
        assertClose(frames[21], Rect(topLeftX: 0, topLeftY: 0, width: 640, height: 1079))
        assertClose(desktop, Rect(topLeftX: 640, topLeftY: 0, width: 640, height: 1079))
        XCTAssertLessThan(frames[21].orDie().maxX, desktop.minX + 0.5)
        XCTAssertLessThan(desktop.maxX, frames[22].orDie().minX + 0.5)
    }

    /// Film 0:31.75: the target halves, nothing else moves
    func testWindowEdgeHalvesTargetOnlySameAxis() async throws {
        try await twoDocksAndDesktop()
        let before = workspace.layoutGeometry.windowFrames
        let beforeDesktop = workspace.layoutGeometry.frames[ObjectIdentifier(workspace.desktop)].orDie().physical
        let plan = plan(23, .split(target: .window(32), side: .right))
        let frames = frames(plan)
        assertClose(frames[31], before[31].orDie())
        assertClose(frames[32], Rect(topLeftX: 640, topLeftY: 0, width: 320, height: 1079))
        assertClose(frames[23], Rect(topLeftX: 960, topLeftY: 0, width: 320, height: 1079))
        assertClose(desktopFrame(plan), beforeDesktop)
    }

    func testWindowEdgeHalvesTargetOnlyCrossAxis() async throws {
        try await twoDocksAndDesktop()
        let before = workspace.layoutGeometry.windowFrames
        let beforeDesktop = workspace.layoutGeometry.frames[ObjectIdentifier(workspace.desktop)].orDie().physical
        let plan = plan(23, .split(target: .window(32), side: .down))
        let frames = frames(plan)
        assertClose(frames[31], before[31].orDie())
        assertClose(frames[32], Rect(topLeftX: 640, topLeftY: 0, width: 640, height: 539.5))
        assertClose(frames[23], Rect(topLeftX: 640, topLeftY: 539.5, width: 640, height: 539.5))
        assertClose(desktopFrame(plan), beforeDesktop)
    }

    /// Film 0:48.0: a full-width row at half height, the layout compressed above it
    func testBottomEdgeMakesFullWidthHalfRow() async throws {
        try await twoDocksAndDesktop()
        let plan = plan(23, .dockRoot(side: .down))
        let frames = frames(plan)
        assertClose(frames[23], Rect(topLeftX: 0, topLeftY: 539.5, width: 1920, height: 539.5))
        assertClose(frames[31], Rect(topLeftX: 0, topLeftY: 0, width: 640, height: 539.5))
        assertClose(desktopFrame(plan), Rect(topLeftX: 1280, topLeftY: 0, width: 640, height: 539.5))
    }

    /// A docked window dropped on the Desktop floats at its drop frame; its neighbours take its slot
    func testUndockClosesOldSlot() async throws {
        try await twoDocksAndDesktop()
        let frame = Rect(topLeftX: 1000, topLeftY: 300, width: 500, height: 400)
        let plan = plan(31, .float, floatFrame: frame)
        let frames = frames(plan)
        assertClose(frames[32], Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1079))
        assertClose(desktopFrame(plan), Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 1079))
        assertClose(frames[31], frame)
        // Put back: nothing changes
        assertEquals(self.plan(31, .none).root, FrozenTreeNode(workspace.rootTilingContainer))
    }

    // MARK: Equivalence

    private struct Case: CustomStringConvertible {
        let fixture: String
        let dragged: UInt32
        let zone: DropZone
        let normalize: Bool
        var description: String { "\(fixture), drag \(dragged), \(zone), normalize \(normalize)" }
    }

    /// Builds a named fixture in a clean world and lays it out
    private func build(_ name: String) async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: "1")
        check(workspace.focusWorkspace())
        switch name {
            case "lone":
                float(21, Rect(topLeftX: 100, topLeftY: 100, width: 600, height: 400))
                float(22, Rect(topLeftX: 900, topLeftY: 300, width: 800, height: 600))
            case "selection", "camera", "hidden":
                let fixture = SelectionFixture()
                float(21, Rect(topLeftX: 1500, topLeftY: 200, width: 300, height: 300))
                if name == "camera" { workspace.setCamera(fixture.vTiles) }
                if name == "hidden" {
                    let desktop = workspace.desktop
                    desktop.unbindFromParent()
                    desktop.bind(to: workspace, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
                }
            default: die("unknown fixture \(name)")
        }
        try await workspace.layoutWorkspace()
    }

    private func cases() -> [Case] {
        let sides = CardinalDirection.allCases
        var zones: [DropZone] = [.float, .none, .tab(targetWindowId: 13), .tab(targetWindowId: 11), .tab(targetWindowId: 21)]
        zones += sides.map { .dockRoot(side: $0) }
        zones += sides.map { .split(target: .desktop, side: $0) }
        zones += [11, 12, 13].flatMap { id in sides.map { .split(target: .window(id), side: $0) } }
        var result: [Case] = []
        for normalize in [false, true] {
            for side in sides {
                result.append(Case(fixture: "lone", dragged: 21, zone: .dockRoot(side: side), normalize: normalize))
                result.append(Case(fixture: "lone", dragged: 21, zone: .split(target: .desktop, side: side), normalize: normalize))
            }
            result.append(Case(fixture: "lone", dragged: 22, zone: .float, normalize: normalize))
            for fixture in ["selection", "camera", "hidden"] {
                for dragged: UInt32 in fixture == "hidden" ? [11, 12, 14] : [11, 12, 14, 21] {
                    for zone in zones { result.append(Case(fixture: fixture, dragged: dragged, zone: zone, normalize: normalize)) }
                }
            }
        }
        return result
    }

    private func withoutMru(_ node: FrozenTreeNode) -> FrozenTreeNode {
        switch node {
            case .window: node
            case .container(let c): .container(withoutMru(c))
            case .desktop(let d): .desktop(FrozenDesktop(weight: d.weight, floats: d.floats, groups: d.groups.map(withoutMru)))
        }
    }

    private func withoutMru(_ c: FrozenContainer) -> FrozenContainer {
        FrozenContainer(children: c.children.map(withoutMru), layout: c.layout, orientation: c.orientation, weight: c.weight, placement: c.placement)
    }

    func testPlannerMatchesApplyDropForEveryZone() async throws {
        let floatFrame = Rect(topLeftX: 200, topLeftY: 150, width: 500, height: 350)
        let all = cases()
        for c in all {
            try await build(c.fixture)
            config.enableNormalizationFlattenContainers = c.normalize
            config.enableNormalizationOppositeOrientationForNestedContainers = c.normalize
            let window = Window.get(byId: c.dragged).orDie()
            let zone = c.zone.forDragged(isFloat: window.isFloatingSubject)
            let planned = plan(c.dragged, zone, floatFrame: floatFrame)

            applyDrop(zone, window: window, workspace: workspace, floatFrame: floatFrame)
            workspace.normalizeContainers()
            let live = FrozenTreeNode(workspace.rootTilingContainer)
            XCTAssertEqual(withoutMru(planned.root), withoutMru(live), "\(c)")
        }
        XCTAssertGreaterThan(all.count, 300)
    }
}
