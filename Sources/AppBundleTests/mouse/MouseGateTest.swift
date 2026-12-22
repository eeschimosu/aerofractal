@testable import AppBundle
import Common
import XCTest

@MainActor
final class MouseGateTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        config.gaps = Gaps(inner: .init(vertical: 10, horizontal: 10), outer: .zero)
        currentlyManipulatedWithMouseWindowId = nil
    }

    override func tearDown() async throws {
        currentlyManipulatedWithMouseWindowId = nil
    }

    private let frame = Rect(topLeftX: 100, topLeftY: 50, width: 800, height: 600)

    /// The 15 Oct snap-back (plan §0): dragging the right window's left edge moves its origin. That move must not
    /// become a dock drag, so `lastAppliedLayoutPhysicalRect` survives and the resize gives the space to the left window
    func testResizeThatMovesOriginIsNotADrag() async throws {
        let workspace = focus.workspace
        let left = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let right = TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        try await workspace.layoutWorkspace()
        let before = try XCTUnwrap(right.lastAppliedLayoutPhysicalRect)
        let leftWidth = try XCTUnwrap(left.lastAppliedLayoutVirtualRect).width
        let rightWidth = try XCTUnwrap(right.lastAppliedLayoutVirtualRect).width
        let down = MouseDown(point: CGPoint(x: before.minX + 1, y: before.minY + 300), windowId: 2, windowFrame: before)

        right.setAxFrame(CGPoint(x: before.minX - 100, y: before.minY), CGSize(width: before.width + 100, height: before.height))
        let point = CGPoint(x: before.minX - 99, y: before.minY + 300)
        let kind = gateMove(right, axRect: try await right.getAxRect(.cancellable), down: down, at: point)
        if kind != .resize { try await moveWithMouse(right, at: point) } // what movedObs does
        try await resizeWithMouse(right)

        assertEquals(kind, .resize)
        assertEquals(right.lastAppliedLayoutPhysicalRect, before)
        assertEquals(right.getWeight(.h), rightWidth + 100)
        assertEquals(left.getWeight(.h), leftWidth - 100)
    }

    /// Review of #20: a top-edge resize starts inside the title strip. Its first AX moves can show the origin and size
    /// barely changed, and a later read can lag behind the size. None of them may start a dock drag
    func testSlowStartTopEdgeResizeIsNotADrag() async throws {
        let workspace = focus.workspace
        let column = TilingContainer.newVTiles(parent: workspace.rootTilingContainer, adaptiveWeight: 1)
        let top = TestWindow.new(id: 1, parent: column)
        let bottom = TestWindow.new(id: 2, parent: column)
        try await workspace.layoutWorkspace()
        let before = try XCTUnwrap(bottom.lastAppliedLayoutPhysicalRect)
        let topHeight = try XCTUnwrap(top.lastAppliedLayoutVirtualRect).height
        let bottomHeight = try XCTUnwrap(bottom.lastAppliedLayoutVirtualRect).height
        let down = MouseDown(point: CGPoint(x: before.minX + 300, y: before.minY + 1), windowId: 2, windowFrame: before)
        var drags: [UInt32] = []

        var kinds: [MoveKind] = []
        // (origin up, height grows): slow start, then growing, then a read whose size lags, then the final frame
        for (up, grow) in [(1.0, 1.0), (10, 10), (6, 1), (20, 20)] as [(CGFloat, CGFloat)] {
            bottom.setAxFrame(CGPoint(x: before.minX, y: before.minY - up), CGSize(width: before.width, height: before.height + grow))
            let point = CGPoint(x: before.minX + 300, y: before.minY + 1 - up)
            let kind = gateMove(bottom, axRect: try await bottom.getAxRect(.cancellable), down: down, at: point) { window, _ in
                drags.append(window.windowId)
            }
            kinds.append(kind)
            if kind == .dockDrag || kind == .move { try await moveWithMouse(bottom, at: point) } // what movedObs does
            try await resizeWithMouse(bottom) // what resizedObs does
        }

        assertEquals(kinds, [.undecided, .resize, .resize, .resize])
        assertEquals(drags, [])
        assertEquals(bottom.lastAppliedLayoutPhysicalRect, before)
        assertEquals(bottom.getWeight(.v), bottomHeight + 20)
        assertEquals(top.getWeight(.v), topHeight - 20)
    }

    func testTitleBarMoveStartsDrag() {
        let down = MouseDown(point: CGPoint(x: 400, y: frame.minY + 14), windowId: 7, windowFrame: frame)
        let moved = Rect(topLeftX: 300, topLeftY: 90, width: frame.width, height: frame.height)
        assertEquals(MoveGate.classify(7, axRect: moved, down: down, lastApplied: nil), .dockDrag)
        let nudged = Rect(topLeftX: frame.minX + 2, topLeftY: frame.minY + 2, width: frame.width, height: frame.height)
        assertEquals(MoveGate.classify(7, axRect: nudged, down: down, lastApplied: nil), .undecided)
        // A unified toolbar: still inside the 52 pt strip
        let toolbar = MouseDown(point: CGPoint(x: 400, y: frame.minY + 51), windowId: 7, windowFrame: frame)
        assertEquals(MoveGate.classify(7, axRect: moved, down: toolbar, lastApplied: nil), .dockDrag)
    }

    func testMoveBelowTitleStripIsNotADrag() {
        let down = MouseDown(point: CGPoint(x: 400, y: frame.minY + 52), windowId: 7, windowFrame: frame)
        let moved = Rect(topLeftX: 300, topLeftY: 90, width: frame.width, height: frame.height)
        assertEquals(MoveGate.classify(7, axRect: moved, down: down, lastApplied: nil), .move)
        // No mouse-down seen: never a dock drag
        assertEquals(MoveGate.classify(7, axRect: moved, down: nil, lastApplied: frame), .move)
    }

    func testMouseDownOnAnotherWindowFallsBackToLastApplied() {
        let down = MouseDown(point: CGPoint(x: 400, y: frame.minY + 10), windowId: 99, windowFrame: Rect(topLeftX: 0, topLeftY: 0, width: 10, height: 10))
        let moved = Rect(topLeftX: 300, topLeftY: 90, width: frame.width, height: frame.height)
        assertEquals(MoveGate.classify(7, axRect: moved, down: down, lastApplied: frame), .dockDrag)
        let resized = Rect(topLeftX: 80, topLeftY: 50, width: frame.width + 20, height: frame.height)
        assertEquals(MoveGate.classify(7, axRect: resized, down: down, lastApplied: frame), .resize)
    }

    func testTrackerRecordsWindowUnderPointer() {
        let tracker = MouseDownTracker.shared
        let saved = tracker.windowUnder
        defer { tracker.windowUnder = saved }
        tracker.windowUnder = { [frame] point in frame.contains(point) ? (7, frame) : nil }
        tracker.record(at: CGPoint(x: 200, y: 60))
        assertEquals(tracker.last, MouseDown(point: CGPoint(x: 200, y: 60), windowId: 7, windowFrame: frame))
        tracker.record(at: CGPoint(x: 5, y: 5))
        assertEquals(tracker.last, MouseDown(point: CGPoint(x: 5, y: 5), windowId: nil, windowFrame: nil))
    }
}
