@testable import AppBundle
import Common
import XCTest

@MainActor
private final class FakeDragEventSource: DragEventSource {
    var handler: (@MainActor (DragEvent) -> Void)?
    private(set) var starts = 0
    private(set) var stops = 0
    func start(_ handler: @escaping @MainActor (DragEvent) -> Void) {
        starts += 1
        self.handler = handler
    }
    func stop() {
        stops += 1
        handler = nil
    }
    func send(_ event: DragEvent) { handler?(event) }
}

@MainActor
private final class FakeDockSink: DockSink {
    private(set) var updates: [DragUpdate] = []
    private(set) var intents: [DropIntent] = []
    func dragUpdated(_ update: DragUpdate) { updates.append(update) }
    func dragEnded(_ intent: DropIntent) { intents.append(intent) }
}

private let ghostty = Rect(topLeftX: 0, topLeftY: 25, width: 960, height: 1055)
private let fixtureScene = DockScene(
    monitorRect: Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055),
    tiles: [.init(windowId: 11, rect: ghostty)],
    desktopRect: nil,
)

@MainActor
final class DragSessionTest: XCTestCase {
    private let source = FakeDragEventSource()
    private let sink = FakeDockSink()
    private let start = ContinuousClock.now
    private var elapsed = Duration.zero
    private var scheduled: [(delay: Duration, body: @MainActor () -> Void)] = []
    private var sceneRequests: [UInt32] = []
    private var scene: DockScene? = fixtureScene
    /// The source only holds the session weakly
    // periphery:ignore - assign-only on purpose, keeps the session alive
    private var session: DragSession?

    override func setUp() async throws {
        setUpWorkspacesForTests()
    }

    private func makeSession() -> DragSession {
        let session = DragSession(
            source: source,
            sceneAt: { [unowned self] _, dragged in
                sceneRequests.append(dragged)
                return scene
            },
            now: { [unowned self] in start + elapsed },
            after: { [unowned self] delay, body in scheduled.append((delay, body)) },
        )
        session.sink = sink
        self.session = session
        return session
    }

    private func runScheduled() {
        let due = scheduled
        scheduled = []
        for item in due { item.body() }
    }

    func testInertWithoutSink() {
        let session = DragSession(source: source, sceneAt: { _, _ in fixtureScene })
        assertEquals(source.starts, 0)
        session.sink = sink
        assertEquals(source.starts, 1)
        session.sink = sink
        assertEquals(source.starts, 1)
        session.sink = nil
        assertEquals(source.stops, 1)
        assertNil(source.handler)
    }

    func testDragToWindowEdgeDropsASplit() {
        let session = makeSession()
        source.send(.windowMoved(windowId: 12, point: CGPoint(x: 1400, y: 500)))
        assertEquals(session.state, .dragging(windowId: 12))
        assertEquals(sink.updates.last?.zone, DropZone.none) // no Desktop in the scene: nothing to float on
        source.send(.pointerMoved(CGPoint(x: 900, y: 500)))
        assertEquals(
            sink.updates.last,
            DragUpdate(
                draggedWindowId: 12,
                point: CGPoint(x: 900, y: 500),
                zone: .split(target: .window(11), side: .right),
            ),
        )
        source.send(.mouseUp(CGPoint(x: 900, y: 500)))
        assertEquals(sink.intents, [DropIntent(draggedWindowId: 12, point: CGPoint(x: 900, y: 500), zone: .split(target: .window(11), side: .right))])
        assertEquals(session.state, .idle)
        assertEquals(sceneRequests.toSet(), [12])
    }

    func testMiddleDwellTurnsIntoTabsWithoutAnotherEvent() {
        let session = makeSession()
        source.send(.windowMoved(windowId: 12, point: CGPoint(x: 500, y: 500)))
        assertEquals(sink.updates.last?.zone, DropZone.none)
        assertEquals(scheduled.map(\.delay), [.milliseconds(400)])
        source.send(.pointerMoved(CGPoint(x: 510, y: 500))) // same middle: the dwell keeps running
        assertEquals(scheduled.count, 1)
        elapsed = .milliseconds(400)
        runScheduled()
        assertEquals(sink.updates.last?.zone, .tab(targetWindowId: 11))
        assertEquals(sink.updates.last?.point, CGPoint(x: 510, y: 500))
        source.send(.mouseUp(CGPoint(x: 510, y: 500)))
        assertEquals(sink.intents.last?.zone, .tab(targetWindowId: 11))
        assertEquals(session.state, .idle)
    }

    func testLeavingTheMiddleRestartsTheDwell() {
        _ = makeSession()
        source.send(.windowMoved(windowId: 12, point: CGPoint(x: 500, y: 500)))
        source.send(.pointerMoved(CGPoint(x: 900, y: 500)))
        elapsed = .milliseconds(300)
        source.send(.pointerMoved(CGPoint(x: 500, y: 500)))
        elapsed = .milliseconds(400)
        let updatesBefore = sink.updates.count
        scheduled.removeFirst().body() // stale expiry from the first visit
        assertEquals(sink.updates.count, updatesBefore)
        source.send(.mouseUp(CGPoint(x: 500, y: 500)))
        assertEquals(sink.intents.last?.zone, DropZone.none)
    }

    func testDwellExpiryAfterMouseUpIsIgnored() {
        _ = makeSession()
        source.send(.windowMoved(windowId: 12, point: CGPoint(x: 500, y: 500)))
        source.send(.mouseUp(CGPoint(x: 500, y: 500)))
        let updatesBefore = sink.updates.count
        elapsed = .milliseconds(400)
        runScheduled()
        assertEquals(sink.updates.count, updatesBefore)
    }

    func testIgnoresStrayEvents() {
        let session = makeSession()
        source.send(.pointerMoved(CGPoint(x: 900, y: 500)))
        source.send(.mouseUp(CGPoint(x: 900, y: 500)))
        assertEquals(sink.updates, [])
        assertEquals(sink.intents, [])
        source.send(.windowMoved(windowId: 12, point: CGPoint(x: 1400, y: 500)))
        source.send(.windowMoved(windowId: 13, point: CGPoint(x: 900, y: 500)))
        assertEquals(session.state, .dragging(windowId: 12))
        assertEquals(sink.updates.map(\.draggedWindowId), [12])
    }

    func testNoSceneMeansNoZone() {
        _ = makeSession()
        scene = nil
        source.send(.windowMoved(windowId: 12, point: CGPoint(x: 900, y: 500)))
        source.send(.mouseUp(CGPoint(x: 900, y: 500)))
        assertEquals(sink.intents.last?.zone, DropZone.none)
    }

    func testLiveSceneSkipsDraggedParkedAndHiddenTabs() {
        let fixture = SelectionFixture()
        check(mainMonitor.setActiveWorkspace(fixture.workspace))
        let rects: [UInt32: Rect] = [
            11: Rect(topLeftX: 0, topLeftY: 0, width: 500, height: 1000),
            12: Rect(topLeftX: 500, topLeftY: 0, width: 500, height: 500),
            13: Rect(topLeftX: 500, topLeftY: 500, width: 250, height: 500),
            14: Rect(topLeftX: 750, topLeftY: 500, width: 250, height: 500),
        ]
        for window in fixture.workspace.rootTilingContainer.allLeafWindowsRecursive {
            window.lastAppliedLayoutPhysicalRect = rects[window.windowId]
        }
        let point = CGPoint(x: 100, y: 100)
        assertEquals(DragSession.liveScene(point, 12)?.tiles.map(\.windowId), [11, 13, 14])

        // A tab group is one tile: its whole rect under the active tab's id
        fixture.innerHTiles.layout = .tabs
        fixture.innerHTiles.lastAppliedLayoutPhysicalRect = Rect(topLeftX: 500, topLeftY: 500, width: 500, height: 500)
        check(fixture.missive.focusWindow())
        assertEquals(DragSession.liveScene(point, 12)?.tiles.map(\.windowId), [11, 14])
        assertEquals(DragSession.liveScene(point, 12)?.tiles.last?.rect, Rect(topLeftX: 500, topLeftY: 500, width: 500, height: 500))
        // Dragging a tab drags its group: the group is not a target
        assertEquals(DragSession.liveScene(point, 13)?.tiles.map(\.windowId), [11, 12])

        fixture.workspace.setCamera(fixture.vTiles)
        assertEquals(DragSession.liveScene(point, 12)?.tiles.map(\.windowId), [14])
        assertEquals(DragSession.liveScene(point, 12)?.monitorRect, mainMonitor.visibleRect)
    }

    func testLiveSceneTakesTheDesktopFromTheTreeAndSkipsFloats() {
        let fixture = SelectionFixture()
        check(mainMonitor.setActiveWorkspace(fixture.workspace))
        let desktop = fixture.workspace.desktop
        let float = TestWindow.new(id: 21, parent: desktop)
        let desktopRect = Rect(topLeftX: 1500, topLeftY: 0, width: 420, height: 1080)
        desktop.lastAppliedLayoutPhysicalRect = desktopRect
        float.lastAppliedLayoutPhysicalRect = Rect(topLeftX: 1600, topLeftY: 100, width: 200, height: 200)
        let point = CGPoint(x: 100, y: 100)
        let scene = DragSession.liveScene(point, 12)
        assertEquals(scene?.desktopRect, desktopRect)
        assertFalse(scene?.tiles.contains { $0.windowId == 21 } ?? true)
        assertEquals(scene?.floats.map(\.windowId), [21]) // Floats are tab targets only (plan v0.5)

        fixture.workspace.setCamera(fixture.vTiles) // off camera: its rect is stale
        assertNil(DragSession.liveScene(point, 12)?.desktopRect)
    }
}
