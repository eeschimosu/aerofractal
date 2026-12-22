@testable import AppBundle
import Common
import XCTest

/// Plan §4.3: a native edge resize of a docked window is a seam drag on that side
@MainActor
final class ResizeWithMouseTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        config.gaps = Gaps(inner: .init(vertical: 10, horizontal: 10), outer: .zero)
        currentlyManipulatedWithMouseWindowId = nil
    }

    override func tearDown() async throws {
        currentlyManipulatedWithMouseWindowId = nil
    }

    private func threeColumns() async throws -> (TestWindow, TestWindow, TestWindow) {
        let workspace = focus.workspace
        let a = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let b = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        let c = TestWindow.new(id: 3, parent: workspace.rootTilingContainer)
        try await workspace.layoutWorkspace()
        return (a, b, c)
    }

    private func dragLeftEdge(_ window: TestWindow, by dx: CGFloat) throws {
        let rect = try XCTUnwrap(window.lastAppliedLayoutPhysicalRect)
        window.setAxFrame(CGPoint(x: rect.minX + dx, y: rect.minY), CGSize(width: rect.width - dx, height: rect.height))
    }

    func testLeftEdgeChangesOnlyAdjacentSibling() async throws {
        let (a, b, c) = try await threeColumns()
        let widths = [a, b, c].map { $0.lastAppliedLayoutVirtualRect!.width }
        try dragLeftEdge(c, by: -100)
        try await resizeWithMouse(c)
        assertEquals([a, b, c].map { $0.getWeight(.h) }, [widths[0], widths[1] - 100, widths[2] + 100])
    }

    func testRightEdgeChangesOnlyAdjacentSibling() async throws {
        let (a, b, c) = try await threeColumns()
        let widths = [a, b, c].map { $0.lastAppliedLayoutVirtualRect!.width }
        let rect = try XCTUnwrap(a.lastAppliedLayoutPhysicalRect)
        a.setAxFrame(nil, CGSize(width: rect.width + 80, height: rect.height))
        try await resizeWithMouse(a)
        assertEquals([a, b, c].map { $0.getWeight(.h) }, [widths[0] + 80, widths[1] - 80, widths[2]])
    }

    func testScreenEdgeResizeSnapsBack() async throws {
        let (a, b, c) = try await threeColumns()
        let weights = [a, b, c].map { $0.getWeight(.h) }
        let before = try XCTUnwrap(a.lastAppliedLayoutPhysicalRect)
        try dragLeftEdge(a, by: 60)
        try await resizeWithMouse(a)
        assertEquals([a, b, c].map { $0.getWeight(.h) }, weights)
        assertEquals(currentlyManipulatedWithMouseWindowId, a.windowId)

        currentlyManipulatedWithMouseWindowId = nil // mouse-up
        try await focus.workspace.layoutWorkspace()
        assertEquals(try await a.getAxRect(.cancellable), before)
    }
}
