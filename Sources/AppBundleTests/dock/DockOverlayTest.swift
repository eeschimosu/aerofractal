@testable import AppBundle
import AppKit
import Common
import XCTest

private struct FixtureMonitor: Monitor {
    var monitorAppKitNsScreenScreensId = 1
    var name = "fixture"
    var rect = Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080)
    var visibleRect = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055)
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
    var isMain = true
}

private let left = FixtureMonitor()
private let right = FixtureMonitor(
    monitorAppKitNsScreenScreensId: 2,
    name: "right",
    rect: Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080),
    visibleRect: Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080),
    isMain: false,
)
private let frame = left.visibleRect

private func update(_ point: CGPoint, _ zone: DropZone) -> DragUpdate {
    DragUpdate(draggedWindowId: 12, point: point, zone: zone)
}

@MainActor
private final class FakeSurface: DockOverlaySurface {
    let monitorId: Int
    private(set) var shown: [DragUpdate] = []
    private(set) var hides = 0
    private(set) var isShown = false
    init(_ monitorId: Int) { self.monitorId = monitorId }
    func show(_ update: DragUpdate, on monitor: any Monitor) {
        assertEquals(monitor.monitorAppKitNsScreenScreensId, monitorId)
        shown.append(update)
        isShown = true
    }
    func hide() {
        hides += 1
        isShown = false
    }
}

@MainActor
private final class RecordingSink: DockSink {
    let name: String
    var onEvent: (String) -> Void = { _ in }
    init(_ name: String) { self.name = name }
    func dragUpdated(_ update: DragUpdate) { onEvent("\(name).updated") }
    func dragEnded(_ intent: DropIntent) { onEvent("\(name).ended") }
}

@MainActor
final class DockOverlayTest: XCTestCase {
    private func render(_ update: DragUpdate) -> DockOverlayLayerTree {
        let tree = DockOverlayLayerTree()
        tree.render(update, frame: frame)
        return tree
    }

    func testOnlyAChipNoTint() {
        let tree = DockOverlayLayerTree()
        XCTAssertNil(tree.root.backgroundColor)
        assertEquals(tree.root.sublayers?.count, 1)
        XCTAssertTrue(tree.chip.isHidden)
        XCTAssertLessThan(tree.chip.backgroundColor!.alpha, 1)
    }

    func testChipNamesTheZoneNextToThePointer() {
        let tree = render(update(CGPoint(x: 900, y: 500), .split(target: .window(11), side: .right)))
        assertEquals(tree.chip.string as? String, "Split right")
        XCTAssertFalse(tree.chip.isHidden)
        // below-right of the pointer: x + offset, panel-local y = 1080 - 500 - offset - height
        let chip = tree.chip.frame
        assertEquals(chip.minX, 900 + DockOverlayLayerTree.chipOffset)
        assertEquals(chip.maxY, frame.maxY - 500 - DockOverlayLayerTree.chipOffset)
    }

    func testChipLabels() {
        assertEquals(DockOverlayLayerTree.label(for: .tab(targetWindowId: 11)), "Tab")
        assertEquals(DockOverlayLayerTree.label(for: .dockRoot(side: .left)), "Dock left")
        assertEquals(DockOverlayLayerTree.label(for: .split(target: .desktop, side: .down)), "Desktop bottom")
        assertEquals(DockOverlayLayerTree.label(for: .float), "Float")
        assertNil(DockOverlayLayerTree.label(for: .none))
    }

    func testNoneHidesTheChip() {
        let tree = render(update(CGPoint(x: 900, y: 500), .split(target: .window(11), side: .right)))
        tree.render(update(CGPoint(x: 500, y: 500), .none), frame: frame)
        XCTAssertTrue(tree.chip.isHidden)
    }

    /// Plan §3.2, film 0:22.25: the slot is the dragged window's rect in the after-layout, drawn by the stage as a
    /// blur of what is under it with no colour of its own, and the overlay draws no slot
    func testPreviewIsFrostedAfterLayoutRect() async throws {
        setUpWorkspacesForTests()
        let workspace = Workspace.get(byName: "1")
        check(workspace.focusWorkspace())
        let window = TestWindow.new(id: 21, parent: workspace.desktop, rect: Rect(topLeftX: 300, topLeftY: 200, width: 800, height: 600))
        window.placeFloat(at: Rect(topLeftX: 300, topLeftY: 200, width: 800, height: 600))
        try await workspace.layoutWorkspace()

        let motion = FakeDockMotion()
        let preview = DockPreview(motion: motion, mouseDown: { nil })
        let point = CGPoint(x: 5, y: 500)
        preview.dragUpdated(DragUpdate(draggedWindowId: 21, point: point, zone: .dockRoot(side: .left)))
        await preview.starting?.value
        let shown = motion.retargets.last.orDie()
        assertEquals(shown.preview, Rect(topLeftX: 0, topLeftY: 0, width: 960, height: 1079)) // half beside the Desktop
        assertNil(shown.targets[21]) // the dragged window is the thumbnail, not a spring
        assertEquals(shown.thumbnail?.frame(windowRect: Rect(topLeftX: 300, topLeftY: 200, width: 800, height: 600)).width, StageThumbnail.maxSide)

        let stage = StageLayerTree()
        XCTAssertEqual(stage.preview.backgroundFilters?.count, 1)
        XCTAssertLessThan(stage.preview.backgroundColor?.alpha ?? 0, 0.2)
        assertEquals(NSColor(cgColor: stage.preview.backgroundColor.orDie())?.usingColorSpace(.deviceRGB)?.saturationComponent, 0)
        assertEquals(DockOverlayLayerTree().root.sublayers?.count, 1)
    }

    func testChipStaysInsideThePanel() {
        let tree = render(update(CGPoint(x: 1915, y: 1075), .dockRoot(side: .right)))
        let chip = tree.chip.frame
        XCTAssertGreaterThanOrEqual(chip.minX, 0)
        XCTAssertLessThanOrEqual(chip.maxX, frame.width)
        XCTAssertGreaterThanOrEqual(chip.minY, 0)
        XCTAssertLessThanOrEqual(chip.maxY, frame.height)
    }

    func testPanelIsClickThroughAndTranslucent() {
        let panel = DockOverlayPanel()
        XCTAssertGreaterThan(panel.level.rawValue, StagePanel.stageLevel.rawValue)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.isOpaque)
        assertEquals(panel.backgroundColor.alphaComponent, 0)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
    }

    func testOverlayFollowsTheMonitorUnderThePointerAndHidesOnDrop() {
        var surfaces: [Int: FakeSurface] = [:]
        let overlay = DockOverlay(
            monitorAt: { $0.x < 1920 ? left : right },
            makeSurface: { id in
                let s = FakeSurface(id)
                surfaces[id] = s
                return s
            },
        )
        let first = update(CGPoint(x: 900, y: 500), .split(target: .window(11), side: .right))
        overlay.dragUpdated(first)
        assertEquals(surfaces[1]?.shown, [first])
        assertEquals(surfaces.count, 1)

        let moved = update(CGPoint(x: 2500, y: 500), .float)
        overlay.dragUpdated(moved)
        assertEquals(surfaces[2]?.shown, [moved])
        assertEquals(surfaces[1]?.isShown, false)

        overlay.dragEnded(DropIntent(draggedWindowId: 12, point: moved.point, zone: .float))
        assertEquals(surfaces[2]?.isShown, false)
        assertEquals(surfaces[1]?.isShown, false)

        overlay.dragUpdated(first) // next drag reuses the panel
        assertEquals(surfaces[1]?.shown.count, 2)
    }

    func testCompositeForwardsInOrder() {
        var log: [String] = []
        let a = RecordingSink("overlay")
        let b = RecordingSink("ops")
        a.onEvent = { log.append($0) }
        b.onEvent = { log.append($0) }
        let composite = CompositeDockSink([a, b])
        let u = update(CGPoint(x: 900, y: 500), .float)
        composite.dragUpdated(u)
        composite.dragEnded(DropIntent(draggedWindowId: 12, point: u.point, zone: .float))
        assertEquals(log, ["overlay.updated", "ops.updated", "overlay.ended", "ops.ended"])
    }
}
