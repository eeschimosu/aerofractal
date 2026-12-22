@testable import AppBundle
import Common
import XCTest

@MainActor
final class FakeStagePresenter: StagePresenter {
    private(set) var shows: [[StageTile]] = []
    private(set) var animations: [(targets: [UInt32: Rect], duration: TimeInterval, completion: @MainActor () -> Void)] = []
    private(set) var retargets: [(targets: [UInt32: Rect], preview: Rect?, thumbnail: (windowId: UInt32, rect: Rect)?)] = []
    private(set) var fadeOuts = 0
    private(set) var hides = 0

    func show(_ monitor: any Monitor, tiles: [StageTile]) { shows.append(tiles) }
    func animate(_ monitor: any Monitor, to targets: [UInt32: Rect], duration: TimeInterval, completion: @escaping @MainActor () -> Void) {
        animations.append((targets, duration, completion))
    }
    func retarget(_ monitor: any Monitor, to targets: [UInt32: Rect], preview: Rect?, thumbnail: (windowId: UInt32, rect: Rect)?, duration: TimeInterval) {
        retargets.append((targets, preview, thumbnail))
    }
    func fadeOut() { fadeOuts += 1 }
    func hide() { hides += 1 }
}

@MainActor
final class StageControllerTest: XCTestCase {
    private var stage: StageController { StageController.shared }
    private var presenter = FakeStagePresenter()
    private var provider = FakeStagePictureProvider()
    private var layouts = 0
    private var layoutRequests = 0
    private var desktop = Rect(topLeftX: 0, topLeftY: 0, width: 0, height: 0)

    override func setUp() async throws {
        setUpWorkspacesForTests()
        stage.tearDown()
        presenter = FakeStagePresenter()
        provider = FakeStagePictureProvider()
        layouts = 0
        layoutRequests = 0
        stage.requestLayoutAfterAbort = { [unowned self] in layoutRequests += 1 }
        stage.presenter = presenter
        stage.provider = provider
        stage.applyLayout = { [unowned self] in
            layouts += 1
            try? await focus.workspace.layoutWorkspace()
        }
    }

    override func tearDown() async throws {
        stage.tearDown()
        stage.presenter = nil
        stage.provider = nil
        stage.applyLayout = StageController.runRealLayout
        stage.layoutTargets = { $0.cameraTargets }
        stage.requestLayoutAfterAbort = { scheduleCancellableCompleteRefreshSession(.stage) }
        currentlyManipulatedWithMouseWindowId = nil
        for window in macosMinimizedWindowsContainer.children { window.unbindFromParent() }
        TrayMenuModel.shared.isEnabled = true
        await activateMode_nonCancellable(mainModeId)
    }

    private func run(_ command: String) async {
        _ = await parseCommand(command).cmdOrDie.run(.defaultEnv)
    }

    /// What `layoutWorkspaces` does first; returns whether the stage took the motion
    private func layout() async -> Bool {
        let intercepted = stage.interceptLayout()
        await stage.task?.value
        return intercepted
    }

    /// A layout pass the stage lets through, as at startup: what it applies is where the next motion starts
    private func layoutAtRest(_ workspace: Workspace) async throws {
        assertFalse(await layout())
        try await workspace.layoutWorkspace()
    }

    private func finishMotion() async {
        presenter.animations.last?.completion()
        await stage.task?.value
    }

    func testZoomInShowsOnceAndAnimatesToCameraTargets() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        await run("zoom-in")
        assertTrue(fixture.workspace.cameraRoot === fixture.vTiles)

        assertTrue(await layout())
        assertEquals(presenter.shows.count, 1)
        assertEquals(presenter.shows.first?.map(\.windowId).sorted(), [11, 12, 13, 14])
        assertTrue(presenter.shows.first?.allSatisfy { $0.image != nil } == true)
        assertEquals(presenter.animations.count, 1)
        assertEquals(presenter.animations.first?.targets, fixture.workspace.cameraTargets)
        assertEquals(presenter.animations.first?.duration, 0.46)
        assertTrue(stage.isAnimating)
        assertTrue(isLayoutFrozen)
        // 11 was visible: captured with the others, none parked yet
        assertEquals(provider.calls.first?.map(\.windowId).sorted(), [11, 12, 13, 14])
        assertEquals(layouts, 0)
    }

    func testTilesStartAtTheRectsBeforeTheChange() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let before = fixture.workspace.rootTilingContainer.allLeafWindowsRecursive.reduce(into: [UInt32: Rect]()) {
            $0[$1.windowId] = $1.lastAppliedLayoutPhysicalRect
        }
        await run("zoom-in")
        _ = await layout()
        let tiles = presenter.shows.first ?? []
        assertEquals(tiles.reduce(into: [UInt32: Rect]()) { $0[$1.windowId] = $1.rect }, before)
    }

    func testCompletionAppliesLayoutOnceThenFades() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        await run("zoom-in")
        _ = await layout()
        presenter.animations.first?.completion()
        presenter.animations.first?.completion() // a stale second call is ignored
        await stage.task?.value
        assertEquals(layouts, 1)
        assertEquals(presenter.fadeOuts, 1)
        assertEquals(stage.phase, .idle)
        assertFalse(isLayoutFrozen)
        assertEquals(fixture.chrome.lastAppliedLayoutPhysicalRect, fixture.workspace.cameraTargets[12])
    }

    func testNoStageWhenNothingMoves() async throws {
        let workspace = Workspace.get(byName: "1")
        let container = TilingContainer.newVTiles(parent: workspace.rootTilingContainer, adaptiveWeight: 1)
        let window = TestWindow.new(id: 1, parent: container)
        check(window.focusWindow())
        try await layoutAtRest(workspace)
        await run("zoom-in")
        assertTrue(workspace.cameraRoot === container)

        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
        assertEquals(presenter.animations.count, 0)
        assertEquals(stage.phase, .idle)
    }

    func testZoomMidFlightRetargetsInsteadOfStacking() async throws {
        let fixture = SelectionFixture()
        check(fixture.missive.focusWindow())
        try await layoutAtRest(fixture.workspace)
        await run("zoom-in")
        _ = await layout()
        await run("zoom-in")
        assertTrue(fixture.workspace.cameraRoot === fixture.innerHTiles)

        assertTrue(await layout())
        assertEquals(presenter.shows.count, 1)
        assertEquals(presenter.animations.count, 2)
        assertEquals(presenter.animations.last?.targets, fixture.workspace.cameraTargets)
        presenter.animations.first?.completion() // superseded
        await stage.task?.value
        assertEquals(layouts, 0)
        presenter.animations.last?.completion()
        await stage.task?.value
        assertEquals(layouts, 1)
    }

    /// v0.4 §5.1: every layout change animates, auto-widen included; a refresh that changes nothing does not
    func testIdleRefreshNeverAnimatesButAutoWidenDoes() async throws {
        let fixture = SelectionFixture()
        check(fixture.missive.focusWindow())
        fixture.workspace.setCamera(fixture.innerHTiles)
        try await layoutAtRest(fixture.workspace)
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
        check(fixture.chrome.focusWindow()) // widens the camera to vTiles
        assertTrue(fixture.workspace.cameraRoot === fixture.vTiles)
        assertTrue(await layout())
        assertEquals(presenter.shows.count, 1)
    }

    func testDisabledStageNeverTouchesThePanel() async throws {
        config.stage.enabled = false
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        await run("zoom-in")
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
        assertEquals(presenter.animations.count, 0)
        assertEquals(provider.calls.count, 0)
    }

    func testEnableOffTearsTheStageDown() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        await run("zoom-in")
        _ = await layout()
        await run("enable off")
        assertEquals(presenter.hides, 1)
        assertEquals(stage.phase, .idle)
        assertFalse(isLayoutFrozen)
        presenter.animations.first?.completion()
        await stage.task?.value
        assertEquals(layouts, 0)
    }

    func testParkedWindowsUseTheCachedPicture() async throws {
        let fixture = SelectionFixture()
        fixture.workspace.setCamera(fixture.vTiles)
        try await layoutAtRest(fixture.workspace)
        await run("zoom-reset")
        _ = await layout()
        // 11 was parked: not captured, cached picture or fallback instead
        assertEquals(provider.calls.first?.map(\.windowId).sorted(), [12, 13, 14])
        assertEquals(presenter.shows.first?.count, 4)
        assertTrue(presenter.shows.first?.first { $0.windowId == 11 }?.image != nil)
    }

    // MARK: v0.4 §5: every layout change through the stage

    func testDockStartsOneTransition() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        applyDrop(.split(target: .window(14), side: .down), window: Window.get(byId: 11).orDie(), workspace: fixture.workspace, floatFrame: nil)

        assertTrue(await layout())
        assertEquals(presenter.shows.count, 1)
        assertEquals(presenter.animations.count, 1)
        assertEquals(presenter.animations.first?.targets, fixture.workspace.cameraTargets)
        assertTrue(await layout()) // mid-flight, nothing new: no second motion
        assertEquals(presenter.animations.count, 1)
        await finishMotion()
        assertEquals(layouts, 1)
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 1)
    }

    func testCloseStartsTransition() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        fixture.missive.closeAxWindow()

        assertTrue(await layout())
        let tiles = presenter.shows.first ?? []
        // A closed window has no picture: its neighbour grows into the space
        assertEquals(tiles.map(\.windowId).sorted(), [11, 12, 13])
        let targets = presenter.animations.first?.targets ?? [:]
        assertEquals(targets[13], fixture.workspace.cameraTargets[13])
        assertTrue((targets[13]?.width ?? 0) > (tiles.first { $0.windowId == 13 }?.rect.width ?? .infinity))
    }

    func testNewFloatStartsNoTransition() async throws {
        let fixture = SelectionFixture()
        let screen = fixture.workspace.workspaceMonitor.visibleRect
        let floatRect = Rect(topLeftX: screen.topLeftX + 100, topLeftY: screen.topLeftY + 100, width: 400, height: 300)
        _ = fixture.workspace.desktop // the Desktop is already a tile, as on a first run: the float is the only change
        try await layoutAtRest(fixture.workspace)
        stage.layoutTargets = { workspace in
            var targets = workspace.cameraTargets
            if workspace.floats.contains(where: { $0.windowId == 30 }) { targets[30] = floatRect }
            return targets
        }
        TestWindow.new(id: 30, parent: fixture.workspace.desktop, rect: floatRect)
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
        try await fixture.workspace.layoutWorkspace()

        // A docked window that appears grows from a zero-width line at its split edge
        TestWindow.new(id: 21, parent: fixture.root)
        assertTrue(await layout())
        let target = fixture.workspace.cameraTargets[21].orDie()
        let start = presenter.shows.first?.first { $0.windowId == 21 }?.rect
        assertEquals(start, Rect(topLeftX: target.minX, topLeftY: target.topLeftY, width: 0, height: target.height))
        assertEquals(presenter.animations.first?.targets[21], target)
        // Captured alone: it is not where a cut of the display shot would find it
        assertEquals(provider.calls.first?.first { $0.windowId == 21 }?.isFloating, true)
    }

    func testFloatsMoveWhenDesktopShrinks() async throws {
        let workspace = Workspace.get(byName: "1")
        let screen = workspace.workspaceMonitor.visibleRect
        desktop = screen
        let float = TestWindow.new(id: 30, parent: workspace.desktop, rect: nil)
        check(float.focusWindow())
        let fractions = Rect(topLeftX: 0.1, topLeftY: 0.1, width: 0.4, height: 0.5)
        floatsAt([30: fractions])
        try await layoutAtRest(workspace)
        let before = stage.layoutTargets(workspace)[30].orDie()

        // A first dock takes the left 45 %: the Desktop keeps the rest and its float scales with it
        desktop = Rect(topLeftX: screen.topLeftX + screen.width * 0.45, topLeftY: screen.topLeftY, width: screen.width * 0.55, height: screen.height)
        assertTrue(await layout())
        let tiles = presenter.shows.first ?? []
        assertEquals(tiles.last?.windowId, 30) // floats on top
        assertEquals(tiles.last?.rect, before)
        let after = presenter.animations.first?.targets[30]
        assertEquals(after, place(fractions, in: desktop))
        assertEquals(after.map { ($0.width / screen.width * 100).rounded() }, 22) // 0.40 of the Desktop, 0.22 of the screen
        assertEquals(provider.calls.first?.first { $0.windowId == 30 }?.isFloating, true)
    }

    func testManipulatedWindowIsNotAnimated() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)

        // A native resize of Chrome moves its neighbours on every event: laid out directly, no stage over it
        currentlyManipulatedWithMouseWindowId = 12
        fixture.vTiles.setWeight(.h, fixture.vTiles.getWeight(.h) + 300)
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
        try await fixture.workspace.layoutWorkspace()

        // Released, then another change: Chrome is drawn where it is and stays out of the motion
        currentlyManipulatedWithMouseWindowId = nil
        fixture.missive.closeAxWindow()
        assertTrue(await layout())
        let chrome = presenter.shows.first?.first { $0.windowId == 12 }
        assertEquals(chrome?.rect, fixture.workspace.cameraTargets[12])
        assertNil(presenter.animations.first?.targets[12])
        assertNotNil(presenter.animations.first?.targets[13])
    }

    func testFirstLayoutAfterStartupIsNotAnimated() async throws {
        let fixture = SelectionFixture()
        await run("zoom-in")
        // Nothing was laid out by this stage yet: every `from` is unknown
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
        try await fixture.workspace.layoutWorkspace()
        await run("zoom-out")
        assertTrue(await layout())
        assertEquals(presenter.shows.count, 1)
    }

    func testSeamDragRunsOnTheStage() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let saved = SeamController.shared.motion
        defer { SeamController.shared.motion = saved }
        let motion = StageSeamMotion()
        SeamController.shared.motion = motion
        let seam = fixture.workspace.seams[0]

        SeamController.shared.beginDrag(seam, in: fixture.workspace, at: seam.rect.center)
        await motion.starting?.value
        assertEquals(stage.phase, .interactive)
        SeamController.shared.dragMoved(to: seam.rect.center + CGPoint(x: 60, y: 0))
        assertEquals(presenter.retargets.last?.targets, fixture.workspace.layoutGeometry.windowFrames)
        assertEquals(layouts, 0) // real windows stay put

        SeamController.shared.endDrag(at: seam.rect.center + CGPoint(x: 100, y: 0))
        assertEquals(stage.phase, .committing)
        assertEquals(layoutRequests, 1)
    }

    func testInteractiveRetargetStartsFromPresentation() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let rest = fixture.workspace.cameraTargets
        assertTrue(await stage.beginInteractive(fixture.workspace))
        assertEquals(stage.phase, .interactive)
        assertTrue(isLayoutFrozen)
        assertEquals(presenter.shows.count, 1)
        assertEquals(presenter.shows.first?.reduce(into: [UInt32: Rect]()) { $0[$1.windowId] = $1.rect }, rest)

        var a = rest
        a[13] = rest[13].map { Rect(topLeftX: $0.topLeftX, topLeftY: $0.topLeftY, width: $0.width / 2, height: $0.height) }
        stage.retarget(a)
        stage.retarget(rest)
        assertEquals(presenter.retargets.map(\.targets), [a, rest])
        assertTrue(await layout()) // real windows stay put meanwhile
        assertEquals(layouts, 0)

        // The panel's springs: a retarget mid-flight starts where the tile is drawn now
        let clock = StageTestClock()
        let tree = StageLayerTree(now: { clock.t }, loadIcon: { _ in nil })
        let frame = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055)
        tree.render(tiles: [StageTile(windowId: 1, rect: frame, bundleId: nil, image: nil)], wallpaper: nil, displayRect: frame, frame: frame, scale: 2)
        tree.animate(to: [1: Rect(topLeftX: 0, topLeftY: 25, width: 960, height: 1055)], duration: 0.46)
        clock.t = 0.1
        let mid = tree.currentFrame(1).orDie()
        assertTrue(mid.width < 1920 && mid.width > 960)
        tree.animate(to: [1: Rect(topLeftX: 960, topLeftY: 25, width: 960, height: 1055)], duration: 0.46)
        assertEquals(tree.motions[1]?.from, mid)
    }

    func testEndInteractiveCommitHandsOverToTransition() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let rest = fixture.workspace.cameraTargets
        assertTrue(await stage.beginInteractive(fixture.workspace))
        stage.retarget(rest, preview: rest[14], thumbnail: StageThumbnail(windowId: 11, grab: rest[11].orDie().center, pointer: rest[14].orDie().center))
        applyDrop(.split(target: .window(14), side: .down), window: Window.get(byId: 11).orDie(), workspace: fixture.workspace, floatFrame: nil)
        stage.endInteractive(commit: true)
        assertEquals(stage.phase, .committing)
        assertTrue(isLayoutFrozen)

        // The drop's refresh session hands over: preview and thumbnail go, one motion to the real layout
        assertTrue(await layout())
        assertNil(presenter.retargets.last?.preview)
        assertNil(presenter.retargets.last?.thumbnail)
        assertEquals(presenter.animations.count, 1)
        assertEquals(presenter.animations.first?.targets, fixture.workspace.cameraTargets)
        await finishMotion()
        assertEquals(layouts, 1)
        assertEquals(presenter.fadeOuts, 1)
        assertEquals(stage.phase, .idle)
        assertFalse(await layout())

        // Cancelled: springs back to where the tiles began, then the real layout once more
        let after = fixture.workspace.cameraTargets
        assertTrue(await stage.beginInteractive(fixture.workspace))
        stage.retarget(rest)
        stage.endInteractive(commit: false)
        assertEquals(presenter.animations.last?.targets, after)
        await finishMotion()
        assertEquals(layouts, 2)
        assertEquals(stage.phase, .idle)
    }

    /// The dragged window is the mouse's during the drag, so the stage leaves it alone; at mouse-up its thumbnail must
    /// grow into its slot (commit) or back to where it began (cancel)
    func testDraggedThumbnailLandsWhenTheDragEnds() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let rest = fixture.workspace.cameraTargets
        let thumbnail = StageThumbnail(windowId: 11, grab: rest[11].orDie().center, pointer: rest[14].orDie().center)
        assertTrue(await stage.beginInteractive(fixture.workspace))
        stage.retarget(rest, preview: rest[14], thumbnail: thumbnail)
        currentlyManipulatedWithMouseWindowId = 11
        assertTrue(await layout()) // an AX move of the dragged window mid-drag
        applyDrop(.split(target: .window(14), side: .down), window: Window.get(byId: 11).orDie(), workspace: fixture.workspace, floatFrame: nil)
        currentlyManipulatedWithMouseWindowId = nil
        stage.endInteractive(commit: true)
        assertTrue(await layout())
        assertEquals(presenter.animations.last?.targets[11], fixture.workspace.cameraTargets[11])
        await finishMotion()

        let after = fixture.workspace.cameraTargets
        assertTrue(await stage.beginInteractive(fixture.workspace))
        stage.retarget(after, preview: nil, thumbnail: thumbnail)
        currentlyManipulatedWithMouseWindowId = 11
        assertTrue(await layout())
        currentlyManipulatedWithMouseWindowId = nil
        stage.endInteractive(commit: false)
        assertEquals(presenter.animations.last?.targets[11], after[11])
    }

    /// A float moved on the Desktop belongs to the mouse: its own moves start no transition, and a running transition
    /// leaves it where the pointer has it
    func testFloatDraggedOnTheDesktopStartsNoTransition() async throws {
        let fixture = SelectionFixture()
        let start = Rect(topLeftX: 1500, topLeftY: 200, width: 300, height: 300)
        let float = TestWindow.new(id: 21, parent: fixture.workspace.desktop, rect: start)
        float.placeFloat(at: start)
        try await layoutAtRest(fixture.workspace)

        float.setAxFrame(CGPoint(x: 1300, y: 400), nil)
        try await moveWithMouse(float)
        assertEquals(currentlyManipulatedWithMouseWindowId, 21)
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)

        // While the mouse holds a window the stage starts nothing: other changes lay out directly
        fixture.missive.closeAxWindow()
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 0)
    }

    func testFloatDraggedDuringATransitionLeavesIt() async throws {
        let fixture = SelectionFixture()
        let start = Rect(topLeftX: 1500, topLeftY: 200, width: 300, height: 300)
        let float = TestWindow.new(id: 21, parent: fixture.workspace.desktop, rect: start)
        float.placeFloat(at: start)
        try await layoutAtRest(fixture.workspace)
        fixture.missive.closeAxWindow()
        assertTrue(await layout())
        assertNotNil(presenter.animations.last?.targets[21])

        float.setAxFrame(CGPoint(x: 1300, y: 400), nil)
        try await moveWithMouse(float)
        assertTrue(await layout()) // mid-flight: the motion retargets without the float
        assertEquals(presenter.animations.count, 2)
        assertNil(presenter.animations.last?.targets[21])
    }

    /// The thumbnail scales from the window's frame at mouse-down when it is known, not from its picture's rect
    func testThumbnailAnchorsOnTheMouseDownFrame() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let rest = fixture.workspace.cameraTargets
        let origin = Rect(topLeftX: 100, topLeftY: 100, width: 480, height: 240)
        let thumbnail = StageThumbnail(windowId: 11, grab: CGPoint(x: 340, y: 110), pointer: CGPoint(x: 700, y: 500), origin: origin)
        assertTrue(await stage.beginInteractive(fixture.workspace))
        stage.retarget(rest, preview: nil, thumbnail: thumbnail)
        assertEquals(presenter.retargets.last?.thumbnail?.rect, thumbnail.frame(windowRect: origin))
        assertNotEquals(thumbnail.frame(windowRect: origin), thumbnail.frame(windowRect: rest[11].orDie()))
    }

    func testEndInteractiveCommitWithoutPendingLayoutStillHandsOver() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        assertTrue(await stage.beginInteractive(fixture.workspace))
        // The drop's own refresh session already ran before the caller ended the session
        applyDrop(.split(target: .window(14), side: .down), window: Window.get(byId: 11).orDie(), workspace: fixture.workspace, floatFrame: nil)
        assertTrue(await layout())
        assertEquals(stage.phase, .interactive)
        stage.endInteractive(commit: true)

        // The stage asks for the pass itself; that pass hands over and the panel comes down
        assertEquals(layoutRequests, 1)
        assertTrue(await layout())
        await finishMotion()
        assertEquals(presenter.fadeOuts, 1)
        assertEquals(stage.phase, .idle)
        assertFalse(isLayoutFrozen)
    }

    func testStageDisabledMidInteractiveTearsDown() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        assertTrue(await stage.beginInteractive(fixture.workspace))
        assertTrue(stage.isAnimating)

        // A config reload turns the stage off mid-drag: the next pass takes the panel down and lays out directly
        config.stage.enabled = false
        assertFalse(await layout())
        assertEquals(presenter.hides, 1)
        assertEquals(stage.phase, .idle)
        assertFalse(stage.isAnimating)
        assertFalse(isLayoutFrozen)
        // The caller's end is a no-op now
        stage.endInteractive(commit: true)
        assertEquals(stage.phase, .idle)
        assertEquals(layoutRequests, 0)
    }

    func testDragThumbnailIsAtMost240pt() async throws {
        let window = Rect(topLeftX: 100, topLeftY: 25, width: 1200, height: 800)
        let big = StageThumbnail(windowId: 12, grab: CGPoint(x: 400, y: 35), pointer: CGPoint(x: 900, y: 500))
        // 240 on the long side; the grabbed point (a quarter across, 10 pt down) stays under the pointer
        assertEquals(big.frame(windowRect: window), Rect(topLeftX: 840, topLeftY: 498, width: 240, height: 160))
        let small = StageThumbnail(windowId: 12, grab: CGPoint(x: 50, y: 10), pointer: CGPoint(x: 60, y: 20))
        assertEquals(small.frame(windowRect: Rect(topLeftX: 0, topLeftY: 0, width: 200, height: 100)), Rect(topLeftX: 10, topLeftY: 10, width: 200, height: 100))

        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        let rest = fixture.workspace.cameraTargets
        assertTrue(await stage.beginInteractive(fixture.workspace))
        let preview = Rect(topLeftX: 0, topLeftY: 25, width: 500, height: 500)
        stage.retarget(rest, preview: preview, thumbnail: StageThumbnail(windowId: 12, grab: rest[12].orDie().center, pointer: CGPoint(x: 300, y: 300)))
        let last = presenter.retargets.last
        let thumbnail = last?.thumbnail
        assertEquals(thumbnail?.windowId, 12)
        assertTrue(thumbnail.map { max($0.rect.width, $0.rect.height) <= StageThumbnail.maxSide } == true)
        assertEquals(thumbnail.map { CGPoint(x: $0.rect.center.x.rounded(), y: $0.rect.center.y.rounded()) }, CGPoint(x: 300, y: 300))
        assertEquals(last?.preview, preview)
        assertNil(last?.targets[12]) // follows the pointer, no spring
    }

    func testTransitionEndsInRealLayout() async throws {
        let fixture = SelectionFixture()
        try await layoutAtRest(fixture.workspace)
        await run("zoom-in")
        assertTrue(await layout())
        await finishMotion()
        let targets = fixture.workspace.cameraTargets
        let parked = fixture.workspace.windowsToPark.toSet()
        for window in fixture.workspace.rootTilingContainer.allLeafWindowsRecursive where !parked.contains(window) {
            assertEquals(window.lastAppliedLayoutPhysicalRect, targets[window.windowId])
            assertEquals(try await window.getAxRect(.nonCancellable), targets[window.windowId])
        }
        assertEquals(presenter.fadeOuts, 1)
        assertEquals(stage.phase, .idle)
        assertFalse(isLayoutFrozen)
        assertFalse(await layout())
    }

    func testFloatBelowMinSizeKeepsFractions() async throws {
        let workspace = Workspace.get(byName: "1")
        let screen = workspace.workspaceMonitor.visibleRect
        desktop = screen
        let float = TestWindow.new(id: 30, parent: workspace.desktop, rect: nil)
        check(float.focusWindow())
        let fractions = Rect(topLeftX: 0.1, topLeftY: 0.1, width: 0.4, height: 0.5)
        floatsAt([30: fractions])
        let minSize = CGSize(width: 700, height: 500)
        // What the Desktop layout does with a float, against an app that refuses frames below its minimum
        stage.applyLayout = { [unowned self] in
            layouts += 1
            guard let target = stage.layoutTargets(workspace)[30] else { return }
            float.lastAppliedLayoutPhysicalRect = target
            float.setAxFrame(target.topLeftCorner, CGSize(width: max(target.width, minSize.width), height: max(target.height, minSize.height)))
        }
        try await layoutAtRest(workspace)
        float.setAxFrame(stage.layoutTargets(workspace)[30]!.topLeftCorner, stage.layoutTargets(workspace)[30]!.size)

        desktop = Rect(topLeftX: screen.topLeftX + screen.width * 0.45, topLeftY: screen.topLeftY, width: screen.width * 0.55, height: screen.height)
        let target = place(fractions, in: desktop)
        assertTrue(target.width < minSize.width)
        assertTrue(await layout())
        let start = ContinuousClock.now
        await finishMotion()
        // The settle poll gives up at its timeout instead of waiting for a frame the app never takes
        assertTrue(ContinuousClock.now - start >= StageController.settleTimeout)
        assertEquals(presenter.fadeOuts, 1)
        assertEquals(stage.phase, .idle)
        let readBack = CGSize(width: 700, height: max(target.height, 500))
        assertEquals(try await float.getAxRect(.nonCancellable)?.size, readBack)
        assertEquals(FrozenWindow(float).readBackSize, readBack)
        // The float keeps its fractions, and nothing moves again
        assertEquals(float.lastAppliedLayoutPhysicalRect, target)
        assertEquals(stage.layoutTargets(workspace)[30], target)
        assertFalse(await layout())
        assertEquals(presenter.shows.count, 1)
    }

    /// Stands in for L1's Desktop placements (plan §2.2): floats at fixed fractions of `desktop`
    private func floatsAt(_ fractions: [UInt32: Rect]) {
        stage.layoutTargets = { [unowned self] workspace in
            var targets = workspace.cameraTargets
            let rect = desktop
            for window in workspace.floats {
                if let f = fractions[window.windowId] { targets[window.windowId] = place(f, in: rect) }
            }
            return targets
        }
    }

    private func place(_ f: Rect, in desktop: Rect) -> Rect {
        Rect(
            topLeftX: desktop.topLeftX + f.topLeftX * desktop.width,
            topLeftY: desktop.topLeftY + f.topLeftY * desktop.height,
            width: f.width * desktop.width,
            height: f.height * desktop.height,
        )
    }

    func testStageConfig() {
        assertEquals(defaultConfig.stage, StageConfig(enabled: true, durationMs: 460))
        let result = parseConfig(
            """
            stage.enabled = false
            stage.duration-ms = 250
            """,
        )
        assertEquals(result.errors, [])
        assertEquals(result.config.stage, StageConfig(enabled: false, durationMs: 250))
        assertEquals(parseConfig("stage.duration-ms = 'fast'").errors.count, 1)
    }
}

private final class StageTestClock {
    var t: CFTimeInterval = 0
}
