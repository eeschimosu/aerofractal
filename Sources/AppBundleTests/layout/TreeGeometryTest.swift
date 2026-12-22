@testable import AppBundle
import Common
import XCTest

@MainActor
final class TreeGeometryTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        config.gaps = Gaps(inner: .init(vertical: 8, horizontal: 10), outer: .init(left: 5, bottom: 6, top: 7, right: 9))
    }

    private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Rect {
        Rect(topLeftX: x, topLeftY: y, width: w, height: h)
    }

    private func axRects(_ ids: [UInt32]) async throws -> [UInt32: Rect] {
        var result: [UInt32: Rect] = [:]
        for id in ids {
            result[id] = try await Window.get(byId: id)!.getAxRect(.cancellable)
        }
        return result
    }

    private func tiledChildren(_ node: TreeNode) -> [TreeNode] {
        guard let container = node as? TilingContainer, container.layout == .tiles else { return [] }
        return container.children + container.children.flatMap(tiledChildren)
    }

    // Rects recorded by TestWindow.setAxFrame on main @ df3076f1, before TreeGeometry existed
    private func assertFramesMatchLayout(_ f: SelectionFixture, _ expected: [UInt32: Rect], file: StaticString = #filePath, line: UInt = #line) async throws {
        let geometry = f.workspace.layoutGeometry
        assertEquals(geometry.windowFrames, expected, file: file, line: line)
        let tiled = tiledChildren(f.workspace.cameraNode)
        try await f.workspace.layoutWorkspace()
        assertEquals(try await axRects([11, 12, 13, 14]).filter { expected.keys.contains($0.key) }, expected, file: file, line: line)
        for node in tiled {
            let orientation = (node.parent as! TilingContainer).orientation
            assertEquals(node.getWeight(orientation), geometry.weight(of: node), file: file, line: line)
            assertEquals(node.lastAppliedLayoutPhysicalRect, geometry.frame(of: node)?.physical, file: file, line: line)
            assertEquals(node.lastAppliedLayoutVirtualRect, geometry.frame(of: node)?.virtual, file: file, line: line)
        }
        assertEquals(f.workspace.layoutGeometry.windowFrames, expected, file: file, line: line) // stable once applied
    }

    func testCameraNil() async throws {
        let f = SelectionFixture()
        try await assertFramesMatchLayout(f, [
            11: r(5, 7, 948, 1066),
            12: r(963, 7, 948, 529),
            13: r(963, 544, 469, 529),
            14: r(1442, 544, 469, 529),
        ])
        assertEquals(f.root.children[0].getWeight(.h), 953)
        assertEquals(f.chrome.getWeight(.v), 533)
        assertEquals(f.missive.getWeight(.h), 474)
    }

    func testCameraVTiles() async throws {
        let f = SelectionFixture()
        f.workspace.setCamera(f.vTiles)
        try await assertFramesMatchLayout(f, [
            12: r(5, 7, 1906, 529),
            13: r(5, 544, 948, 529),
            14: r(963, 544, 948, 529),
        ])
        assertEquals(f.root.children[0].getWeight(.h), 1) // outside the camera: untouched
        assertEquals(f.missive.getWeight(.h), 953)
    }

    func testCameraInner() async throws {
        let f = SelectionFixture()
        f.workspace.setCamera(f.innerHTiles)
        try await assertFramesMatchLayout(f, [
            13: r(5, 7, 948, 1066),
            14: r(963, 7, 948, 1066),
        ])
        assertEquals(f.chrome.getWeight(.v), 1)
    }

    func testCanvasIgnoresCamera() {
        let f = SelectionFixture()
        let expected = f.workspace.layoutGeometry.windowFrames
        f.workspace.setCamera(f.innerHTiles)
        assertEquals(f.workspace.canvasGeometry.windowFrames, expected)
    }

    func testCameraTargetsWithoutCameraAreTheLayout() {
        let f = SelectionFixture()
        assertEquals(f.workspace.cameraTargets, f.workspace.layoutGeometry.windowFrames)
    }

    func testOffCameraTargetsLieOutsideOnTheCorrectSide() {
        let f = SelectionFixture()
        let visible = f.workspace.workspaceMonitor.visibleRectPaddedByOuterGaps

        f.workspace.setCamera(f.vTiles)
        var targets = f.workspace.cameraTargets
        assertEquals(targets.keys.sorted(), [11, 12, 13, 14])
        assertTrue(targets[11]!.maxX <= visible.minX) // Ghostty flies off to the left
        for id: UInt32 in [12, 13, 14] {
            assertEquals(targets[id], f.workspace.layoutGeometry.windowFrames[id])
        }

        f.workspace.setCamera(f.innerHTiles)
        targets = f.workspace.cameraTargets
        assertTrue(targets[11]!.maxX <= visible.minX) // left
        assertTrue(targets[12]!.maxY <= visible.minY) // Chrome flies off the top
        assertTrue(targets[12]!.minX >= visible.minX && targets[12]!.maxX <= visible.maxX + 1)
    }

    func testTransform() {
        let source = r(100, 100, 200, 100)
        let target = r(0, 0, 1000, 1000)
        assertEquals(TreeGeometry.transform(source, from: source, to: target), target)
        assertEquals(TreeGeometry.transform(r(0, 100, 100, 50), from: source, to: target), r(-500, 0, 500, 500))
    }

    func testDesktopIsPlacedLikeATile() {
        let workspace = Workspace.get(byName: name)
        let root = workspace.rootTilingContainer
        TestWindow.new(id: 1, parent: root)
        let desktop = workspace.desktop
        let geometry = workspace.layoutGeometry
        assertEquals(geometry.windowFrames[1], r(5, 7, 948, 1066))
        assertEquals(geometry.frame(of: desktop)?.physical, r(963, 7, 948, 1066))
        assertEquals(geometry.weight(of: desktop), 953)
    }

    func testFloatsScaleWithDesktop() {
        let workspace = Workspace.get(byName: name)
        let desktop = workspace.desktop
        let float = TestWindow.new(id: 2, parent: desktop)
        let placement = FloatPlacement(x: 0.1, y: 0.2, width: 0.5, height: 0.25)
        float.floatPlacement = placement
        // Alone, the Desktop is the whole layout rect, and its float area takes in the outer gaps: the visible rect
        assertEquals(workspace.layoutRect, r(5, 7, 1906, 1066))
        assertEquals(workspace.layoutGeometry.floatArea(of: desktop), r(0, 0, 1920, 1080))
        assertEquals(workspace.layoutGeometry.windowFrames[2], placement.rect(in: r(0, 0, 1920, 1080)))

        // A dock on the left: the Desktop shrinks to the right half, and the float with it, size and position
        let docked = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        docked.bind(to: workspace.rootTilingContainer, adaptiveWeight: 1, index: 0)
        let half = r(963, 7, 948, 1066)
        assertEquals(workspace.layoutGeometry.frame(of: desktop)?.physical, half)
        let area = r(963, 0, 957, 1080) // the outer gaps on the top, right and bottom edges; the inner gap stays
        assertEquals(workspace.layoutGeometry.floatArea(of: desktop), area)
        assertEquals(workspace.layoutGeometry.windowFrames[2], placement.rect(in: area))
        assertEquals(float.floatPlacement, placement) // layout never rewrites it
    }

    func testFloatReadBackSizeIsPushedInsideDesktop() {
        let workspace = Workspace.get(byName: name)
        let float = TestWindow.new(id: 1, parent: workspace.desktop)
        let placement = FloatPlacement(x: 0.6, y: 0.1, width: 0.3, height: 0.2)
        float.floatPlacement = placement
        float.floatReadBackSize = CGSize(width: 1000, height: 300) // the app's minimum is wider than its fraction
        let desktop = r(0, 0, 1920, 1080)
        assertEquals(workspace.layoutGeometry.windowFrames[1], r(desktop.maxX - 1000, desktop.topLeftY + 0.1 * desktop.height, 1000, 300))
        assertEquals(float.floatPlacement, placement) // the fractions are kept, so it grows back when the Desktop grows

        float.placeFloat(at: r(100, 100, 500, 400)) // the user resizes it: a new placement, no read-back
        assertNil(float.floatReadBackSize)
    }

    func testFirstRunFractionsMoveNothing() async throws {
        let workspace = Workspace.get(byName: name)
        // The fixture's outer gaps are 5, 6, 7 and 9 pt: windows at the visible rect's edges sit inside those gaps
        let frames: [UInt32: Rect] = [
            1: r(100, 200, 800, 600),
            2: r(37.5, 11, 1300, 950.25),
            3: workspace.workspaceMonitor.visibleRect, // maximized
            4: r(0, 300, 700, 500), // touches the left edge
            5: r(1320, 580, 600, 500), // touches the right and bottom edges
            6: r(400, 0, 900, 1080), // touches the top and bottom edges
        ]
        var windows: [TestWindow] = []
        for (id, rect) in frames.sorted(by: { $0.key < $1.key }) {
            let window = TestWindow.new(id: id, parent: workspace.desktop, rect: rect)
            window.placeFloat(at: rect)
            windows.append(window)
        }
        let geometry = workspace.layoutGeometry
        for (id, rect) in frames {
            assertTrue(geometry.windowFrames[id]!.isClose(to: rect, tolerance: 0.001))
        }
        try await workspace.layoutWorkspace()
        assertEquals(windows.map(\.setAxFrameCount), [0, 0, 0, 0, 0, 0]) // no AX frame is set at all
        assertEquals(try await axRects([1, 2, 3, 4, 5, 6]), frames)
    }

    func testFrozenAndLiveGeometryAgree() {
        let f = SelectionFixture()
        TestWindow.new(id: 20, parent: f.workspace.desktop).floatPlacement = FloatPlacement(x: 0.2, y: 0.1, width: 0.6, height: 0.5)
        for camera in [nil, f.vTiles, f.innerHTiles, f.workspace.desktop] as [TreeNode?] {
            f.workspace.setCamera(camera)
            let live = f.workspace.layoutGeometry
            let frozen = f.workspace.geometry(of: FrozenTreeNode(f.workspace.cameraNode))
            assertEquals(live.windows, frozen.windows)
            assertEquals(live.windowWeights, frozen.windowWeights)
            assertEquals(live.weights, frozen.weights)
            for node in [f.root, f.vTiles, f.innerHTiles, f.workspace.desktop] as [TreeNode] {
                assertEquals(live.frame(of: node), frozen.frame(of: node))
            }
        }
    }
}
