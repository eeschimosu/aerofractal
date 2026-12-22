@testable import AppBundle
import Common
import XCTest

@MainActor
final class DoubleClickTest: XCTestCase {
    private var workspace: Workspace!
    private var windowUnder: (@MainActor (CGPoint) -> (windowId: UInt32, frame: Rect)?)!
    private var roleAt: (@MainActor (CGPoint) -> String?)!
    private let monitor = DoubleClickMonitor.shared

    override func setUp() async throws {
        setUpWorkspacesForTests()
        workspace = Workspace.get(byName: name)
        windowUnder = MouseDownTracker.shared.windowUnder
        roleAt = monitor.roleAt
        monitor.roleAt = { _ in nil }
    }

    override func tearDown() async throws {
        MouseDownTracker.shared.windowUnder = windowUnder
        monitor.roleAt = roleAt
    }

    /// 1 | Desktop[2], laid out
    private func setUpFixture() async throws -> (window: Rect, desktop: Rect, float: Rect) {
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let desktop = workspace.desktop
        let floatRect = Rect(topLeftX: 1200, topLeftY: 300, width: 400, height: 300)
        TestWindow.new(id: 2, parent: desktop, rect: floatRect).placeFloat(at: floatRect)
        assertTrue(Window.get(byId: 1)!.focusWindow())
        try await workspace.layoutWorkspace()
        let geometry = workspace.layoutGeometry
        return (
            try XCTUnwrap(geometry.frame(of: Window.get(byId: 1)!)?.physical),
            try XCTUnwrap(geometry.frame(of: desktop)?.physical),
            try XCTUnwrap(geometry.frame(of: Window.get(byId: 2)!)?.physical),
        )
    }

    private func stubWindowUnder(_ hits: [(UInt32, Rect)]) {
        MouseDownTracker.shared.windowUnder = { point in
            hits.first { $0.1.contains(point) }.map { (windowId: $0.0, frame: $0.1) }
        }
    }

    func testTitleBarHit() async throws {
        let (window, _, _) = try await setUpFixture()
        stubWindowUnder([(1, window)])
        monitor.roleAt = { _ in "AXToolbar" }
        let title = CGPoint(x: window.center.x, y: window.minY + 10)
        assertEquals(monitor.target(at: title), .window(1))
        assertNil(monitor.target(at: CGPoint(x: window.center.x, y: window.minY + 100))) // below the title strip
        monitor.roleAt = { _ in "AXButton" }
        assertNil(monitor.target(at: title)) // a control in the title bar
    }

    func testDesktopHit() async throws {
        let (window, desktop, float) = try await setUpFixture()
        stubWindowUnder([(1, window), (2, float)])
        let wallpaper = CGPoint(x: desktop.minX + 50, y: desktop.maxY - 50)
        assertFalse(float.contains(wallpaper))
        assertEquals(monitor.target(at: wallpaper), .desktop)
        assertTrue(workspace.hideDesktop())
        assertNil(monitor.target(at: wallpaper)) // hidden: no Desktop to hit
    }

    func testFloatOverDesktopIsNotDesktopHit() async throws {
        let (_, _, float) = try await setUpFixture()
        let body = CGPoint(x: float.center.x, y: float.minY + 150)
        // Even when the window list misses the float, its rect covers the Desktop there
        stubWindowUnder([])
        assertNil(monitor.target(at: body))
        // Found in the window list: below its title strip it's no hit at all
        stubWindowUnder([(2, float)])
        assertNil(monitor.target(at: body))
        assertEquals(monitor.target(at: CGPoint(x: float.center.x, y: float.minY + 5)), .window(2))
    }
}
