@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class Pillar3AuditRegressionTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        currentlyManipulatedWithMouseWindowId = nil
    }

    override func tearDown() async throws {
        currentlyManipulatedWithMouseWindowId = nil
        gcMonitors([mainMonitor])
    }

    // P0 #1: docking at screen edge (including SplitFinderIntent) while camera is on a float must not crash
    func testDockAtScreenEdgeWhileCameraOnFloatDoesNotCrash() async {
        let workspace = focus.workspace
        let docked = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let float = TestWindow.new(id: 2, parent: workspace.desktop)
        check(float.focusWindow())
        _ = await parseCommand("zoom-in --window").cmdOrDie.run(.defaultEnv)
        workspace.normalizeContainers()
        assertTrue(workspace.cameraNode === float)

        applyDrop(.dockRoot(side: .right), window: docked, workspace: workspace, floatFrame: nil)
        assertTrue(docked.parent is TilingContainer)
    }

    func testSplitFinderWhileCameraOnFloatSingleDisplayDoesNotCrash() async {
        let workspace = focus.workspace
        let float = TestWindow.new(id: 2, parent: workspace.desktop)
        check(float.focusWindow())
        _ = await parseCommand("zoom-in --window").cmdOrDie.run(.defaultEnv)
        workspace.normalizeContainers()
        assertTrue(workspace.cameraNode === float)

        let intent = SplitFinderIntent()
        intent.arm(
            beside: workspace.rootTilingContainer.mostRecentDockedWindowRecursive?.windowId,
            workspace: workspace,
            bundleId: TestApp.shared.rawAppBundleId!,
        )
        let finder = TestWindow.new(id: 3, parent: workspace.desktop)
        assertTrue(intent.windowDetected(finder))
        assertTrue(finder.parent is TilingContainer)
    }

    func testDropPlannerScreenEdgeWhileCameraOnFloatProducesValidTree() async {
        let workspace = focus.workspace
        let docked = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let float = TestWindow.new(id: 2, parent: workspace.desktop)
        check(float.focusWindow())
        _ = await parseCommand("zoom-in --window").cmdOrDie.run(.defaultEnv)
        workspace.normalizeContainers()

        let planned = DropPlanner.plan(
            FrozenTreeNode(workspace.rootTilingContainer),
            camera: .window(float.windowId),
            layoutSize: workspace.layoutRect.size,
            dragged: docked.windowId,
            zone: .dockRoot(side: .right),
            floatFrame: nil,
            normalization: .init(
                flatten: config.enableNormalizationFlattenContainers,
                oppositeOrientation: config.enableNormalizationOppositeOrientationForNestedContainers,
            ),
            floatArea: { workspace.floatArea(of: $0) },
        )
        let desktop = planned.camera
        if case .container(let container) = desktop {
            assertTrue(container.children.contains { if case .desktop = $0 { true } else { false } })
        } else {
            XCTFail("Expected planned camera to wrap Desktop with docked window")
        }
    }

    // P1 #2: native resize, ResizeCommand, and zoomed resize -> zoom-out must never yield negative widths
    func testNativeResizeClampsAdjacentSiblingPositive() async throws {
        let workspace = focus.workspace
        let a = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let b = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        try await workspace.layoutWorkspace()
        let rect = try XCTUnwrap(b.lastAppliedLayoutPhysicalRect)
        b.setAxFrame(CGPoint(x: rect.minX - 1100, y: rect.minY), CGSize(width: rect.width + 1100, height: rect.height))
        try await resizeWithMouse(b)
        currentlyManipulatedWithMouseWindowId = nil
        try await workspace.layoutWorkspace()

        let aRect = try XCTUnwrap(a.lastAppliedLayoutPhysicalRect)
        let bRect = try XCTUnwrap(b.lastAppliedLayoutPhysicalRect)
        XCTAssertGreaterThan(aRect.width, 0)
        XCTAssertGreaterThan(bRect.width, 0)
    }

    func testResizeCommandClampsSiblingsPositive() async throws {
        let workspace = focus.workspace
        let a = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let b = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        try await workspace.layoutWorkspace()
        check(b.focusWindow())
        _ = await parseCommand("resize width +1200").cmdOrDie.run(.defaultEnv)
        try await workspace.layoutWorkspace()

        let aRect = try XCTUnwrap(a.lastAppliedLayoutPhysicalRect)
        let bRect = try XCTUnwrap(b.lastAppliedLayoutPhysicalRect)
        XCTAssertGreaterThan(aRect.width, 0)
        XCTAssertGreaterThan(bRect.width, 0)
    }

    func testZoomedResizeThenZoomOutKeepsPositiveWidths() async throws {
        let workspace = focus.workspace
        _ = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        _ = TestWindow.new(id: 5, parent: workspace.rootTilingContainer)
        _ = TestWindow.new(id: 6, parent: workspace.rootTilingContainer)
        let v = TilingContainer.newVTiles(parent: workspace.rootTilingContainer, adaptiveWeight: 1)
        let inner = TilingContainer.newHTiles(parent: v, adaptiveWeight: 1)
        let a = TestWindow.new(id: 2, parent: inner)
        let b = TestWindow.new(id: 3, parent: inner)
        _ = TestWindow.new(id: 4, parent: v)
        try await workspace.layoutWorkspace()
        check(b.focusWindow())
        workspace.setCamera(inner)
        try await workspace.layoutWorkspace()
        _ = await parseCommand("resize width +700").cmdOrDie.run(.defaultEnv)
        try await workspace.layoutWorkspace()
        workspace.setCamera(nil)
        try await workspace.layoutWorkspace()

        let aRect = try XCTUnwrap(a.lastAppliedLayoutPhysicalRect)
        let bRect = try XCTUnwrap(b.lastAppliedLayoutPhysicalRect)
        XCTAssertGreaterThan(aRect.width, 0)
        XCTAssertGreaterThan(bRect.width, 0)
    }

    // P1 #3: zoom-out must not bounce back into a collapsed focused window on validateCamera
    func testZoomOutDoesNotGetStuckOnCollapsedWindow() async throws {
        let workspace = focus.workspace
        _ = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let v = TilingContainer.newVTiles(parent: workspace.rootTilingContainer, adaptiveWeight: 1)
        _ = TestWindow.new(id: 2, parent: v)
        let inner = TilingContainer.newHTiles(parent: v, adaptiveWeight: 1)
        let windows = (3 ... 11).map { TestWindow.new(id: UInt32($0), parent: inner) }
        check(windows[0].focusWindow())
        try await workspace.layoutWorkspace()

        workspace.setCamera(windows[0])
        workspace.normalizeContainers()
        _ = await parseCommand("zoom-out").cmdOrDie.run(.defaultEnv)
        workspace.normalizeContainers()
        assertTrue(workspace.cameraNode === inner)

        _ = await parseCommand("zoom-out").cmdOrDie.run(.defaultEnv)
        workspace.normalizeContainers()
        assertTrue(workspace.cameraNode === v)

        _ = await parseCommand("zoom-out").cmdOrDie.run(.defaultEnv)
        workspace.normalizeContainers()
        assertTrue(workspace.cameraNode === workspace.rootTilingContainer)
    }

    // P1 #4: slow float that settles before deadline must clear floatReadBackSize
    func testSlowFloatSettlingBeforeDeadlineClearsReadBackSize() async throws {
        let stage = StageController.shared
        stage.tearDown()
        defer {
            stage.tearDown()
            stage.presenter = nil
            stage.provider = nil
            stage.applyLayout = StageController.runRealLayout
        }
        let presenter = FakeStagePresenter()
        stage.presenter = presenter
        stage.provider = FakeStagePictureProvider()
        stage.requestLayoutAfterAbort = {}

        let workspace = focus.workspace
        let float = TestWindow.new(id: 2, parent: workspace.desktop)
        float.floatPlacement = FloatPlacement(x: 0, y: 0, width: 0.5, height: 0.5)
        try await workspace.layoutWorkspace()
        let big = try XCTUnwrap(float.lastAppliedLayoutPhysicalRect)

        stage.applyLayout = {
            try? await workspace.layoutWorkspace()
            guard let target = float.lastAppliedLayoutPhysicalRect else { return }
            float.setAxFrame(big.topLeftCorner, big.size)
            Task.startUnstructured { @MainActor in
                try? await Task.sleep(for: .milliseconds(40))
                float.setAxFrame(target.topLeftCorner, target.size)
            }
        }
        _ = stage.interceptLayout()
        await stage.task?.value
        _ = TestWindow.new(id: 1, parent: workspace.rootTilingContainer, adaptiveWeight: WEIGHT_AUTO)
        assertTrue(stage.interceptLayout())
        await stage.task?.value
        presenter.animations.last?.completion()
        await stage.task?.value

        assertNil(float.floatReadBackSize)
    }

    // P1 #5: StagePanelPresenter.animate with missing panel must invoke completion immediately
    func testStagePanelPresenterMissingPanelInvokesCompletion() {
        var completed = false
        StagePanelPresenter().animate(mainMonitor, to: [:], duration: 0.01) { completed = true }
        assertTrue(completed)
    }

    // P2: stage.duration-ms and gaps range validation
    func testConfigRejectsInvalidStageDurationAndNegativeGaps() {
        assertEquals(parseConfig("stage.duration-ms = 0").errors.count, 1)
        assertEquals(parseConfig("stage.duration-ms = 9000").errors.count, 1)
        assertEquals(parseConfig("gaps.inner.horizontal = -5").errors.count, 1)
    }

    // P2: dissolving single-tab float group retargets cameraRoot to surviving float
    func testDissolvingFloatGroupRetargetsCameraToSurvivingTab() {
        let workspace = focus.workspace
        let group = TilingContainer(parent: workspace.desktop, adaptiveWeight: 1, .h, .tabs, index: INDEX_BIND_LAST)
        let tab = TestWindow.new(id: 90, parent: group)
        workspace.setCamera(group)
        workspace.desktop.normalizeFloatGroups()
        assertTrue(workspace.cameraNode === tab)
    }
}
