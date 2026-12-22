@testable import AppBundle
import Common
import XCTest

/// Ghostty | Chrome on a 1920x1080 display with a 25 pt menu bar
private enum DockFixture {
    static let monitor = Rect(topLeftX: 0, topLeftY: 25, width: 1920, height: 1055)
    static let ghostty = Rect(topLeftX: 0, topLeftY: 25, width: 960, height: 1055)
    static let chrome = Rect(topLeftX: 960, topLeftY: 25, width: 960, height: 1055)
    static let scene = DockScene(monitorRect: monitor, tiles: [.init(windowId: 11, rect: ghostty), .init(windowId: 12, rect: chrome)], desktopRect: nil)
    /// Ghostty docked, the Desktop on the right half
    static let withDesktop = DockScene(monitorRect: monitor, tiles: [.init(windowId: 11, rect: ghostty)], desktopRect: chrome)
}

final class DropZoneResolverTest: XCTestCase {
    private func region(_ x: CGFloat, _ y: CGFloat, _ scene: DockScene = DockFixture.scene, _ metrics: DockMetrics = .default) -> DropRegion {
        DropZoneResolver.region(at: CGPoint(x: x, y: y), in: scene, metrics: metrics)
    }

    private func zone(_ x: CGFloat, _ y: CGFloat, _ scene: DockScene, dwell: Duration = .zero) -> DropZone {
        let point = CGPoint(x: x, y: y)
        return DropZoneResolver.zone(for: DropZoneResolver.region(at: point, in: scene), dwell: dwell)
    }

    func testWindowMiddle() {
        assertEquals(region(500, 500), .windowMiddle(windowId: 11))
        assertEquals(region(1440, 550), .windowMiddle(windowId: 12))
    }

    func testWindowEdgeBandSplitsOnTheNearestSide() {
        assertEquals(region(900, 500), .windowEdge(windowId: 11, side: .right))
        assertEquals(region(1000, 500), .windowEdge(windowId: 12, side: .left))
        assertEquals(region(500, 60), .windowEdge(windowId: 11, side: .up))
        assertEquals(region(500, 1000), .windowEdge(windowId: 11, side: .down))
        // 22 % of 960 = 211.2 pt from the left edge of Chrome
        assertEquals(region(960 + 211, 500), .windowEdge(windowId: 12, side: .left))
        assertEquals(region(960 + 212, 500), .windowMiddle(windowId: 12))
    }

    func testEdgeBandFollowsMetrics() {
        var metrics = DockMetrics.default
        metrics.edgeBandFraction = 0.05
        assertEquals(region(900, 500, DockFixture.scene, metrics), .windowMiddle(windowId: 11))
        assertEquals(region(950, 500, DockFixture.scene, metrics), .windowEdge(windowId: 11, side: .right))
    }

    func testScreenEdgeBeatsWindowEdge() {
        assertEquals(region(10, 500), .screenEdge(.left))
        assertEquals(region(1910, 500), .screenEdge(.right))
        assertEquals(region(500, 30), .screenEdge(.up))
        assertEquals(region(500, 1070), .screenEdge(.down))
        assertEquals(region(500, 10), .screenEdge(.up)) // menu bar, outside visibleRect
        assertEquals(region(24, 500), .windowEdge(windowId: 11, side: .left))
    }

    /// Film 0:47.25 → 0:48.0: near the Desktop's bottom the slot is inside its column, at the screen edge it is a
    /// full-width row
    func testScreenEdgeBeatsDesktopEdge() {
        let scene = DockFixture.withDesktop
        assertEquals(region(1400, 1000, scene), .desktopEdge(.down))
        assertEquals(region(1400, 1070, scene), .screenEdge(.down))
        assertEquals(region(1910, 500, scene), .screenEdge(.right))
        assertEquals(zone(1400, 1070, scene), .dockRoot(side: .down))
    }

    /// The band is min(22 %, 120 pt): 120 pt on a 960 pt wide Desktop, 22 % on a narrow one
    func testDesktopEdgeBandDocksBesideDesktop() {
        let scene = DockFixture.withDesktop
        assertEquals(region(960 + 119, 500, scene), .desktopEdge(.left))
        assertEquals(region(960 + 121, 500, scene), .desktop)
        assertEquals(zone(960 + 100, 500, scene), .split(target: .desktop, side: .left))
        assertEquals(zone(1400, 25 + 100, scene), .split(target: .desktop, side: .up))

        let narrow = DockScene(monitorRect: DockFixture.monitor, tiles: [], desktopRect: Rect(topLeftX: 1500, topLeftY: 25, width: 400, height: 1055))
        assertEquals(region(1500 + 87, 500, narrow), .desktopEdge(.left)) // 22 % of 400 = 88
        assertEquals(region(1500 + 89, 500, narrow), .desktop)
    }

    func testDesktopMiddleFloats() {
        let scene = DockFixture.withDesktop
        assertEquals(region(1440, 550, scene), .desktop)
        assertEquals(zone(1440, 550, scene), .float)
        // A docked window still wins over the Desktop next to it
        assertEquals(zone(900, 500, scene), .split(target: .window(11), side: .right))
    }

    /// No Desktop in the scene (hidden): nowhere to float, so the drop puts the window back. A gap does the same
    func testHiddenDesktopPutsBack() {
        let hidden = DockScene(monitorRect: DockFixture.monitor, tiles: [.init(windowId: 11, rect: DockFixture.ghostty)], desktopRect: nil)
        assertEquals(region(1400, 500, hidden), .empty)
        assertEquals(zone(1400, 500, hidden), DropZone.none)
    }

    func testZones() {
        let scene = DockFixture.withDesktop
        assertEquals(zone(900, 500, scene), .split(target: .window(11), side: .right))
        assertEquals(zone(5, 500, scene), .dockRoot(side: .left))
    }

    func testMiddleBecomesTabsAfterDwell() {
        let scene = DockFixture.scene
        assertEquals(zone(1440, 700, scene, dwell: .milliseconds(399)), DropZone.none)
        assertEquals(zone(1440, 700, scene, dwell: .milliseconds(400)), .tab(targetWindowId: 12))
    }
}
