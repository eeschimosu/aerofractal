@testable import AppBundle
import Common
import XCTest

@MainActor
final class ZoomCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    private var workspace: Workspace!
    private var vTiles: TilingContainer!
    private var innerHTiles: TilingContainer!

    // Ghostty(11) | (Chrome(12) / (Obsidian(13) | Missive(14)))
    private func setUpFixture() {
        workspace = Workspace.get(byName: name)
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
        assertTrue(Window.get(byId: 14)!.focusWindow())
    }

    private func run(_ command: String) async {
        await parseCommand(command).cmdOrDie.run(.defaultEnv)
    }

    private func rect(_ windowId: UInt32) async throws -> Rect {
        try await Window.get(byId: windowId)!.getAxRect(.cancellable)!
    }

    private var monitorRect: Rect { workspace.workspaceMonitor.visibleRectPaddedByOuterGaps }

    private func assertInsideMonitor(_ r: Rect, file: StaticString = #filePath, line: UInt = #line) {
        assertTrue(r.minX >= monitorRect.minX && r.maxX <= monitorRect.maxX + 1, file: file, line: line)
        assertTrue(r.minY >= monitorRect.minY && r.maxY <= monitorRect.maxY + 1, file: file, line: line)
    }

    func testParse() {
        assertNil(parseCommand("zoom-in").errorOrNil)
        assertNil(parseCommand("zoom-out").errorOrNil)
        assertNil(parseCommand("zoom-reset").errorOrNil)
        assertNil(parseCommand("zoom-back").errorOrNil)
        assertNil(parseCommand("zoom-forward --workspace 1").errorOrNil)
        assertNotNil(parseCommand("zoom-in foo").errorOrNil)
    }

    // Acceptance test 1
    func testZoomInFromWholeWorkspace() async throws {
        setUpFixture()
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === vTiles)
        assertEquals(workspace.windowsToPark.map(\.windowId), [11])

        try await workspace.layoutWorkspace()
        for id: UInt32 in [12, 13, 14] {
            assertInsideMonitor(try await rect(id))
        }
        assertEquals(try await rect(12).width, monitorRect.width)
    }

    // Acceptance test 2
    func testZoomInTwiceMoreReachesInnerContainer() async throws {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === innerHTiles)
        assertEquals(workspace.windowsToPark.map(\.windowId).sorted(), [11, 12])

        try await workspace.layoutWorkspace()
        assertEquals(try await rect(13).width + (try await rect(14).width), monitorRect.width)
    }

    // Acceptance test 3
    func testZoomOutRestoresRects() async throws {
        setUpFixture()
        try await workspace.layoutWorkspace()
        var before: [UInt32: Rect] = [:]
        for id: UInt32 in 11 ... 14 { before[id] = try await rect(id) }

        await run("zoom-in")
        await run("zoom-in")
        try await workspace.layoutWorkspace()
        await run("zoom-out")
        try await workspace.layoutWorkspace()
        await run("zoom-out")
        await run("zoom-out")
        assertNil(workspace.cameraRoot)
        assertEquals(workspace.windowsToPark, [])

        try await workspace.layoutWorkspace()
        for id: UInt32 in 11 ... 14 {
            let a = try await rect(id)
            let b = before[id]!
            assertTrue(abs(a.topLeftX - b.topLeftX) <= 1 && abs(a.topLeftY - b.topLeftY) <= 1)
            assertTrue(abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1)
        }
    }

    func testZoomOutGoesOneLevelUp() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("zoom-out")
        assertTrue(workspace.cameraRoot === vTiles)
    }

    func testZoomReset() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("zoom-reset")
        assertNil(workspace.cameraRoot)
        assertEquals(workspace.windowsToPark, [])
    }

    // Acceptance test 4
    func testCloseWindowInZoomedContainerHandsCameraToPromotedChild() async {
        setUpFixture()
        config.enableNormalizationFlattenContainers = true
        await run("zoom-in")
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === innerHTiles)

        await run("close --window-id 13")
        workspace.normalizeContainers()
        assertTrue(workspace.cameraRoot === Window.get(byId: 14))
        assertEquals(workspace.windowsToPark.map(\.windowId).sorted(), [11, 12])
    }

    func testEmptiedCameraContainerMovesCameraToParent() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("close --window-id 13")
        await run("close --window-id 14")
        workspace.normalizeContainers()
        assertTrue(workspace.cameraRoot === vTiles)
    }

    func testClosedCameraWindowNeverLeavesDanglingCamera() async {
        setUpFixture()
        config.enableNormalizationFlattenContainers = true
        await run("zoom-in")
        await run("zoom-in")
        await run("close --window-id 13")
        workspace.normalizeContainers()
        await run("close --window-id 14")
        workspace.normalizeContainers()
        assertTrue(workspace.cameraRoot.map { $0.isBound } ?? true)
        assertFalse(workspace.cameraRoot is Window)
    }

    // Acceptance test 6 (widening part; history is another lane)
    func testFocusOutsideCameraWidensToRoot() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 11")
        assertNil(workspace.cameraRoot)
        assertEquals(workspace.windowsToPark, [])
    }

    func testFocusOutsideCameraWidensToLowestCommonAncestor() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 12")
        assertTrue(workspace.cameraRoot === vTiles)
    }

    func testFocusInsideCameraKeepsCamera() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 13")
        assertTrue(workspace.cameraRoot === innerHTiles)
    }

    func testFocusFloatWidensCameraToItsDesktop() async {
        setUpFixture()
        TestWindow.new(id: 20, parent: workspace.desktop)
        assertTrue(Window.get(byId: 14)!.focusWindow())
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 20")
        assertTrue(workspace.isInCamera(workspace.desktop))
    }

    func testZoomInUsesSelectionAndClearsIt() async {
        setUpFixture()
        await run("focus parent")
        await run("focus parent")
        assertTrue(workspace.selection === vTiles)
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === vTiles)
        assertNil(workspace.selection)

        await run("focus parent")
        assertTrue(workspace.selection === innerHTiles)
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === innerHTiles)
        assertNil(workspace.selection)
    }

    func testSelectionStopsAtCamera() async {
        setUpFixture()
        await run("zoom-in")
        await run("focus parent")
        await run("focus parent")
        await run("focus parent")
        assertTrue(workspace.selection === vTiles)
    }

    // Acceptance test 7
    func testDirectionalFocusStopsAtCameraEdge() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 13")
        await run("focus left")
        assertEquals(focus.windowOrNil?.windowId, 13)
        await run("focus up")
        assertEquals(focus.windowOrNil?.windowId, 13)
        assertTrue(workspace.cameraRoot === innerHTiles)
        await run("focus right")
        assertEquals(focus.windowOrNil?.windowId, 14)
    }

    func testDirectionalFocusWrapsInsideCamera() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 13")
        await run("focus --boundaries-action wrap-around-the-workspace left")
        assertEquals(focus.windowOrNil?.windowId, 14)
        assertTrue(workspace.cameraRoot === innerHTiles)
    }

    func testDirectionalFocusLeavesContainerWithoutCamera() async {
        setUpFixture()
        await run("focus --window-id 13")
        await run("focus left")
        assertEquals(focus.windowOrNil?.windowId, 11)
    }

    func testDfsFocusIsConfinedToCamera() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus dfs-next")
        assertEquals(focus.windowOrNil?.windowId, 14)
        await run("focus --window-id 13")
        await run("focus dfs-prev")
        assertEquals(focus.windowOrNil?.windowId, 13)
        await run("focus --window-id 14")
        await run("focus --boundaries-action wrap-around-the-workspace dfs-next")
        assertEquals(focus.windowOrNil?.windowId, 13)
        assertTrue(workspace.cameraRoot === innerHTiles)
    }

    func testZoomBackAfterTwoZoomInsRestoresPreviousCamera() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("zoom-back")
        assertTrue(workspace.cameraRoot === vTiles)
        await run("zoom-back")
        assertNil(workspace.cameraRoot)
        assertEquals(await parseCommand("zoom-back").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 2)
        await run("zoom-forward")
        assertTrue(workspace.cameraRoot === vTiles)
        await run("zoom-forward")
        assertTrue(workspace.cameraRoot === innerHTiles)
    }

    func testNewZoomAfterBackDropsForwardEntries() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("zoom-back")
        await run("zoom-reset")
        assertEquals(await parseCommand("zoom-forward").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 2)
        await run("zoom-back")
        assertTrue(workspace.cameraRoot === vTiles)
    }

    // Acceptance test 6: auto-widen doesn't push, but back returns to the camera before it
    func testZoomBackAfterWidenReturnsToInnerContainer() async {
        setUpFixture()
        await run("zoom-in")
        await run("zoom-in")
        await run("focus --window-id 11")
        assertNil(workspace.cameraRoot)
        await run("zoom-back")
        assertTrue(workspace.cameraRoot === innerHTiles)
        assertEquals(focus.windowOrNil?.windowId, 14)
        workspace.validateCamera()
        assertTrue(workspace.cameraRoot === innerHTiles)
    }

    func testZoomBackSurvivesFlattenOfIntermediateContainer() async {
        setUpFixture()
        config.enableNormalizationFlattenContainers = true
        await run("zoom-in")
        await run("zoom-in")
        await run("zoom-reset")
        await run("close --window-id 12")
        workspace.normalizeContainers()
        assertFalse(vTiles.isBound)

        await run("zoom-back")
        assertTrue(workspace.cameraRoot === innerHTiles)
        assertTrue(innerHTiles.isBound)
        await run("zoom-back")
        assertTrue(workspace.cameraRoot === innerHTiles)
        await run("zoom-back")
        assertNil(workspace.cameraRoot)
    }

    func testCameraHistoryIsBounded() async {
        setUpFixture()
        for _ in 0 ..< 40 {
            await run("zoom-in")
            await run("zoom-out")
        }
        assertEquals(workspace.cameraHistory.entries.count, CameraHistory.capacity)
    }

    func testParseWindowAndDesktopFlags() {
        assertNil(parseCommand("zoom-in --window").errorOrNil)
        assertNil(parseCommand("zoom-in --desktop").errorOrNil)
        assertNotNil(parseCommand("zoom-in --window --desktop").errorOrNil)
    }

    func testWindowToggle() async throws {
        setUpFixture()
        await run("zoom-in --window")
        assertTrue(workspace.cameraRoot === Window.get(byId: 14))
        try await workspace.layoutWorkspace()
        assertEquals(try await rect(14).width, monitorRect.width)
        await run("zoom-in --window")
        assertNil(workspace.cameraRoot)
    }

    func testWindowToggleReturnsToThePreviousCamera() async {
        setUpFixture()
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === vTiles)
        await run("zoom-in --window")
        await run("zoom-in --window")
        assertTrue(workspace.cameraRoot === vTiles)
    }

    func testDesktopToggle() async {
        setUpFixture()
        // One float: its anchor alone would name the float, not the Desktop
        let desktop = workspace.desktop
        let frame = Rect(topLeftX: 100, topLeftY: 100, width: 400, height: 300)
        TestWindow.new(id: 15, parent: desktop, rect: frame).placeFloat(at: frame)
        await run("zoom-in --desktop")
        assertTrue(workspace.cameraRoot === desktop)
        assertEquals(workspace.windowsToPark.map(\.windowId).sorted(), [11, 12, 13, 14])
        await run("zoom-in --desktop")
        assertNil(workspace.cameraRoot)
        await run("zoom-forward")
        assertTrue(workspace.cameraRoot === desktop)
    }

    func testFloatFocusKeepsPlacement() async throws {
        setUpFixture()
        let desktop = workspace.desktop
        let frame = Rect(topLeftX: 100, topLeftY: 100, width: 400, height: 300)
        let float = TestWindow.new(id: 15, parent: desktop, rect: frame)
        float.placeFloat(at: frame)
        assertTrue(float.focusWindow())
        try await workspace.layoutWorkspace()
        let placement = float.floatPlacement
        let before = try await rect(15)

        await run("zoom-in --window")
        assertTrue(workspace.cameraRoot === float)
        try await workspace.layoutWorkspace()
        assertEquals(try await rect(15).width, workspace.layoutRect.width)
        assertEquals(float.floatPlacement, placement)

        await run("zoom-in --window")
        assertNil(workspace.cameraRoot)
        try await workspace.layoutWorkspace()
        assertTrue(try await rect(15).isClose(to: before, tolerance: 0.001))
    }
}
