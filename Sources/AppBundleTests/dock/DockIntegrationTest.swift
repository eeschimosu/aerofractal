@testable import AppBundle
import Common
import XCTest

@MainActor
private final class FakeDragEventSource: DragEventSource {
    var handler: (@MainActor (DragEvent) -> Void)?
    func start(_ handler: @escaping @MainActor (DragEvent) -> Void) { self.handler = handler }
    func stop() { handler = nil }
    func send(_ event: DragEvent) { handler?(event) }
}

@MainActor
private final class FakeSurface: DockOverlaySurface {
    private(set) var shown: [DragUpdate] = []
    private(set) var isShown = false
    func show(_ update: DragUpdate, on _: any Monitor) {
        shown.append(update)
        isShown = true
    }
    func hide() { isShown = false }
}

/// Records what the drag asks of the stage
@MainActor
final class FakeDockMotion: DockMotion {
    struct Retarget: Equatable {
        let targets: [UInt32: Rect]
        let preview: Rect?
        let thumbnail: StageThumbnail?
    }

    var isOnStage = true
    private(set) var begun: [Workspace] = []
    private(set) var retargets: [Retarget] = []
    private(set) var ends: [Bool] = []

    func begin(_ workspace: Workspace) async -> Bool {
        begun.append(workspace)
        return isOnStage
    }

    func retarget(_ targets: [UInt32: Rect], preview: Rect?, thumbnail: StageThumbnail?) {
        retargets.append(Retarget(targets: targets, preview: preview, thumbnail: thumbnail))
    }

    func end(commit: Bool) { ends.append(commit) }
}

@MainActor
private final class NoopSink: DockSink {
    func dragUpdated(_: DragUpdate) {}
    func dragEnded(_: DropIntent) {}
}

/// The wired sink (chip, drop ops, stage preview) on a real `DragSession` over the laid-out `SelectionFixture`
/// (Ghostty 11 | (Chrome 12 / (Obsidian 13 | Missive 14))) on the 1920 x 1080 test display
@MainActor
final class DockIntegrationTest: XCTestCase {
    private var fixture: SelectionFixture!
    private let source = FakeDragEventSource()
    private let surface = FakeSurface()
    private let motion = FakeDockMotion()
    private var preview: DockPreview!
    private var relayouts = 0
    private var session: DragSession!
    /// Inside Ghostty's right edge band
    private let ghosttyRightEdge = CGPoint(x: 900, y: 500)

    override func setUp() async throws {
        setUpWorkspacesForTests()
        fixture = SelectionFixture()
        try await fixture.workspace.layoutWorkspace()
        session = DragSession(source: source, sceneAt: DragSession.liveScene)
        let surface = surface
        preview = DockPreview(motion: motion, mouseDown: { nil })
        session.sink = CompositeDockSink([
            DockOverlay(makeSurface: { _ in surface }),
            DockDropSink(relayout: { [unowned self] in relayouts += 1 }, mouseDown: { nil }),
            preview,
        ])
    }

    override func tearDown() async throws {
        DragSession.shared.sink = nil
        currentlyManipulatedWithMouseWindowId = nil
    }

    private func tree() -> [String] {
        let app = " " + (TestApp.shared.name ?? "")
        return fixture.workspace.treeLines(focusedWindow: nil).map { $0.replacingOccurrences(of: app, with: "") }
    }

    func testDragStartShowsOverlayWithoutTreeChange() {
        let before = tree()
        source.send(.windowMoved(windowId: 14, point: ghosttyRightEdge))
        source.send(.pointerMoved(ghosttyRightEdge))
        assertEquals(session.state, .dragging(windowId: 14))
        assertTrue(surface.isShown)
        assertEquals(surface.shown.last?.zone, .split(target: .window(11), side: .right))
        assertEquals(tree(), before)
        assertEquals(relayouts, 0)
    }

    func testDropOnSplitChangesTreeAndHidesOverlay() async {
        source.send(.windowMoved(windowId: 14, point: ghosttyRightEdge))
        source.send(.mouseUp(ghosttyRightEdge))
        await preview.starting?.value
        assertEquals(motion.ends, [true]) // the stage hands over to the real layout
        assertEquals(session.state, .idle)
        assertFalse(surface.isShown)
        assertEquals(relayouts, 1)
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11",
            "  ├ window 14",
            "  └ v_tiles",
            "    ├ window 12",
            "    └ h_tiles",
            "      └ window 13",
        ])
    }

    func testDockConfigAttachesAndDetachesSink() {
        let disabled = parseConfig("dock.enabled = false")
        assertEquals(disabled.errors, [])
        assertEquals(disabled.config.dock, DockConfig(enabled: false))
        assertEquals(defaultConfig.dock, DockConfig(enabled: true))

        var made = 0
        let makeSink: @MainActor () -> any DockSink = {
            made += 1
            return NoopSink()
        }
        let session = DragSession(source: FakeDragEventSource(), sceneAt: { _, _ in nil })
        syncDockSink(defaultConfig, session: session, makeSink: makeSink)
        assertNotNil(session.sink)
        syncDockSink(defaultConfig, session: session, makeSink: makeSink)
        assertEquals(made, 1)
        syncDockSink(disabled.config, session: session, makeSink: makeSink)
        assertNil(session.sink)
    }

    func testDockDisabledKeepsSwapOnDrag() {
        let ghosttyCenter = CGPoint(x: 400, y: 500)
        syncDockSink(defaultConfig, session: .shared, makeSink: { NoopSink() })
        moveTilingWindow(fixture.missive, at: ghosttyCenter)
        assertEquals((fixture.root.children.first as? Window)?.windowId, 11) // dock on: no swap mid-drag

        syncDockSink(parseConfig("dock.enabled = false").config, session: .shared)
        assertNil(DragSession.shared.sink)
        moveTilingWindow(fixture.missive, at: ghosttyCenter)
        assertEquals((fixture.root.children.first as? Window)?.windowId, 14) // dock off: the old swap
    }

    /// Film 0:41-0:42: the neighbours move to the after-layout while hovering and follow the pointer to the next zone
    func testNeighboursRetargetWhileHovering() async {
        source.send(.windowMoved(windowId: 14, point: ghosttyRightEdge))
        await preview.starting?.value
        assertEquals(motion.begun.count, 1)
        var last = motion.retargets.last.orDie()
        // Ghostty halves, Missive leaves its slot to Obsidian, Chrome stays
        assertEquals(last.targets[11], Rect(topLeftX: 0, topLeftY: 0, width: 480, height: 1079))
        assertEquals(last.targets[13], Rect(topLeftX: 960, topLeftY: 539.5, width: 960, height: 539.5))
        assertEquals(last.targets[12], Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 539.5))
        assertNil(last.targets[14])
        assertEquals(last.preview, Rect(topLeftX: 480, topLeftY: 0, width: 480, height: 1079))
        assertEquals(last.thumbnail, StageThumbnail(windowId: 14, grab: ghosttyRightEdge, pointer: ghosttyRightEdge))

        let pointer = CGPoint(x: 910, y: 520)
        source.send(.pointerMoved(pointer)) // same zone: only the thumbnail follows
        last = motion.retargets.last.orDie()
        assertEquals(last.targets, [:])
        assertEquals(last.thumbnail?.pointer, pointer)

        let chromeTop = CGPoint(x: 1440, y: 60)
        source.send(.pointerMoved(chromeTop)) // the top edge band of Chrome
        last = motion.retargets.last.orDie()
        assertEquals(last.targets[11], Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1079))
        assertEquals(last.targets[12], Rect(topLeftX: 960, topLeftY: 269.75, width: 960, height: 269.75))
        assertEquals(last.preview, Rect(topLeftX: 960, topLeftY: 0, width: 960, height: 269.75))
        assertEquals(relayouts, 0)
    }

    func testLeavingZonesSpringsBack() async {
        let before = tree()
        let atRest = fixture.workspace.layoutGeometry.windowFrames.filter { $0.key != 14 }
        source.send(.windowMoved(windowId: 14, point: ghosttyRightEdge))
        await preview.starting?.value
        assertNotEquals(motion.retargets.last?.targets, atRest)

        let ghosttyMiddle = CGPoint(x: 400, y: 500)
        source.send(.pointerMoved(ghosttyMiddle)) // a window's middle before the dwell: no zone
        let last = motion.retargets.last.orDie()
        assertEquals(last.targets, atRest)
        assertNil(last.preview)

        source.send(.mouseUp(ghosttyMiddle))
        assertEquals(motion.ends, [false])
        assertEquals(tree(), before)
    }

    func testThumbnailCarriesTheMouseDownFrame() async {
        let frame = Rect(topLeftX: 960, topLeftY: 539.5, width: 480, height: 539.5)
        let down = MouseDown(point: CGPoint(x: 1200, y: 550), windowId: 14, windowFrame: frame)
        let preview = DockPreview(motion: motion, mouseDown: { down })
        preview.dragUpdated(DragUpdate(draggedWindowId: 14, point: ghosttyRightEdge, zone: .split(target: .window(11), side: .right)))
        await preview.starting?.value
        assertEquals(motion.retargets.last?.thumbnail, StageThumbnail(windowId: 14, grab: down.point, pointer: ghosttyRightEdge, origin: frame))
    }
}
