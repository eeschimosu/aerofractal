@testable import AppBundle
import Common
import XCTest

@MainActor
private final class RecordingSink: DockSink {
    let name: String
    let log: (String) -> Void
    init(_ name: String, _ log: @escaping (String) -> Void) {
        self.name = name
        self.log = log
    }
    func dragUpdated(_: DragUpdate) { log("\(name) update") }
    func dragEnded(_: DropIntent) { log("\(name) end") }
}

/// Each zone applied to the `SelectionFixture` (Ghostty 11 | (Chrome 12 / (Obsidian 13 | Missive 14))), shown as `list-tree`
@MainActor
final class DockDropTest: XCTestCase {
    private var fixture: SelectionFixture!
    private let anywhere = CGPoint(x: 500, y: 500)

    override func setUp() async throws {
        setUpWorkspacesForTests()
        fixture = SelectionFixture()
    }

    private func drop(_ windowId: UInt32, _ zone: DropZone) {
        applyDrop(zone, window: Window.get(byId: windowId).orDie(), workspace: fixture.workspace, floatFrame: nil)
    }

    private func tree() -> [String] {
        let app = " " + (TestApp.shared.name ?? "")
        return fixture.workspace.treeLines(focusedWindow: nil).map { $0.replacingOccurrences(of: app, with: "") }
    }

    func testSplitAlongParentInsertsSibling() {
        drop(14, .split(target: .window(11), side: .right))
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

    func testSplitAcrossParentWrapsTarget() {
        drop(14, .split(target: .window(11), side: .down))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ v_tiles",
            "  │ ├ window 11",
            "  │ └ window 14",
            "  └ v_tiles",
            "    ├ window 12",
            "    └ h_tiles",
            "      └ window 13",
        ])
    }

    func testSplitBeforeTargetInNestedParent() {
        drop(11, .split(target: .window(12), side: .up))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  └ v_tiles",
            "    ├ window 11",
            "    ├ window 12",
            "    └ h_tiles",
            "      ├ window 13",
            "      └ window 14",
        ])
    }

    func testSplitFollowedByNormalization() {
        config.enableNormalizationFlattenContainers = true
        drop(13, .split(target: .window(11), side: .up))
        fixture.workspace.normalizeContainers()
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ v_tiles",
            "  │ ├ window 13",
            "  │ └ window 11",
            "  └ v_tiles",
            "    ├ window 12",
            "    └ window 14",
        ])
    }

    func testSplitOntoItselfIsNoop() {
        let before = tree()
        drop(11, .split(target: .window(11), side: .left))
        assertEquals(tree(), before)
    }

    func testDockRootAlongRoot() {
        drop(14, .dockRoot(side: .left))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 14",
            "  ├ window 11",
            "  └ v_tiles",
            "    ├ window 12",
            "    └ h_tiles",
            "      └ window 13",
        ])
    }

    func testDockRootAcrossRootWrapsRoot() {
        drop(14, .dockRoot(side: .down))
        assertEquals(tree(), [
            "workspace 1",
            "└ v_tiles",
            "  ├ h_tiles",
            "  │ ├ window 11",
            "  │ └ v_tiles",
            "  │   ├ window 12",
            "  │   └ h_tiles",
            "  │     └ window 13",
            "  └ window 14",
        ])
    }

    func testDockRootUsesCamera() {
        fixture.workspace.setCamera(fixture.vTiles)
        drop(14, .dockRoot(side: .down))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11 ~",
            "  └ v_tiles C",
            "    ├ window 12",
            "    ├ h_tiles",
            "    │ └ window 13",
            "    └ window 14",
        ])
    }

    func testDockRootAcrossCameraWrapsCamera() {
        fixture.workspace.setCamera(fixture.vTiles)
        drop(11, .dockRoot(side: .right))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  └ h_tiles C",
            "    ├ v_tiles",
            "    │ ├ window 12",
            "    │ └ h_tiles",
            "    │   ├ window 13",
            "    │   └ window 14",
            "    └ window 11",
        ])
    }

    func testFloatKeepsTheWindowWhereItIs() {
        _ = fixture.workspace.desktop
        drop(14, .float)
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11",
            "  ├ v_tiles",
            "  │ ├ window 12",
            "  │ └ h_tiles",
            "  │   └ window 13",
            "  └ desktop",
            "    └ window 14",
        ])
    }

    func testFloatingWindowDocks() {
        _ = fixture.workspace.desktop
        drop(14, .float)
        drop(14, .split(target: .window(13), side: .left))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11",
            "  ├ v_tiles",
            "  │ ├ window 12",
            "  │ └ h_tiles",
            "  │   ├ window 14",
            "  │   └ window 13",
            "  └ desktop",
        ])
    }

    func testTabWrapsTargetInAGroup() {
        drop(11, .tab(targetWindowId: 13))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  └ v_tiles",
            "    ├ window 12",
            "    └ h_tiles",
            "      ├ tabs",
            "      │ ├ window 13 ~",
            "      │ └ window 11",
            "      └ window 14",
        ])
    }

    func testNoneKeepsThePreDragPlace() {
        let before = tree()
        drop(14, .none)
        assertEquals(tree(), before)
    }

    func testSinkAppliesThenRelayoutsOnce() {
        var relayouts = 0
        let sink = DockDropSink(relayout: { relayouts += 1 }, mouseDown: { nil })
        sink.dragUpdated(DragUpdate(draggedWindowId: 14, point: anywhere, zone: .float))
        assertEquals(relayouts, 0)
        sink.dragEnded(DropIntent(draggedWindowId: 14, point: anywhere, zone: .dockRoot(side: .left)))
        assertEquals(relayouts, 1)
        assertEquals(tree()[2], "  ├ window 14")
    }

    func testSinksFanOutInOrder() {
        var log: [String] = []
        let sinks = CompositeDockSink([RecordingSink("overlay") { log.append($0) }, RecordingSink("drop") { log.append($0) }])
        sinks.dragUpdated(DragUpdate(draggedWindowId: 14, point: anywhere, zone: .none))
        sinks.dragEnded(DropIntent(draggedWindowId: 14, point: anywhere, zone: .none))
        assertEquals(log, ["overlay update", "drop update", "overlay end", "drop end"])
    }

    func testFloatWithoutDesktopIsNoop() {
        let before = tree()
        drop(14, .float)
        assertEquals(tree(), before)
    }

    func testFloatDropPlacesTheWindowAtItsDropFrame() {
        let desktop = fixture.workspace.desktop
        let frame = Rect(topLeftX: 100, topLeftY: 200, width: 400, height: 300)
        applyDrop(.float, window: fixture.missive, workspace: fixture.workspace, floatFrame: frame)
        assertTrue(fixture.missive.parent === desktop)
        assertEquals(fixture.missive.floatPlacement, FloatPlacement(frame, in: desktop.placementRect.orDie()))
    }

    func testHiddenDesktopTakesNoDrop() {
        let desktop = fixture.workspace.desktop
        desktop.unbindFromParent()
        desktop.bind(to: fixture.workspace, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
        let before = tree()
        drop(14, .float)
        drop(14, .split(target: .desktop, side: .left))
        assertEquals(tree(), before)
    }

    func testSplitBesideDesktop() {
        _ = fixture.workspace.desktop
        drop(14, .split(target: .desktop, side: .left))
        assertEquals(tree(), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11",
            "  ├ v_tiles",
            "  │ ├ window 12",
            "  │ └ h_tiles",
            "  │   └ window 13",
            "  ├ window 14",
            "  └ desktop",
        ])
    }
}
