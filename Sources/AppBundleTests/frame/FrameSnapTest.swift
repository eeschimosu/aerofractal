@testable import AppBundle
import Common
import XCTest

@MainActor
final class FrameSnapTest: XCTestCase {
    /// A | B side by side, C under both, on a 1000 × 1000 screen
    private let a = FrameSpace(rect: Rect(topLeftX: 0, topLeftY: 0, width: 500, height: 500), fraction: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), hasWindow: true)
    private let b = FrameSpace(rect: Rect(topLeftX: 500, topLeftY: 0, width: 500, height: 500), fraction: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), hasWindow: true)
    private let c = FrameSpace(rect: Rect(topLeftX: 0, topLeftY: 500, width: 1000, height: 500), fraction: CGRect(x: 0, y: 0.5, width: 1, height: 0.5), hasWindow: false)

    func testHalfAreaRule() {
        // 60 % of A, 40 % of B (by width), nothing of C
        let drag = Rect(topLeftX: 200, topLeftY: 0, width: 500, height: 500)
        let selection = FrameSnap.select(drag, in: [a, b, c])
        assertEquals(selection?.spaces, [a])
        assertEquals(FrameSnap.hint(selection), "Release to focus 1 space · Esc to cancel")
        // Exactly half is not more than half
        assertNil(FrameSnap.select(Rect(topLeftX: 0, topLeftY: 0, width: 250, height: 500), in: [a]))
    }

    func testUnionRect() {
        let drag = Rect(topLeftX: 100, topLeftY: 50, width: 850, height: 900) // 72 % of A, 81 % of B, 76 % of C
        let selection = FrameSnap.select(drag, in: [a, b, c])
        assertEquals(selection?.spaces, [a, b, c])
        assertEquals(selection?.outline, Rect(topLeftX: 0, topLeftY: 0, width: 1000, height: 1000)) // snapped, not the drag
        assertEquals(selection?.camera, CGRect(x: 0, y: 0, width: 1, height: 1))
        assertEquals(FrameSnap.hint(selection), "Release to focus 3 spaces · Esc to cancel")
        // Tabs of one group share a rect and count once
        let tab = FrameSpace(rect: a.rect, fraction: a.fraction, hasWindow: true)
        assertEquals(FrameSnap.select(drag, in: [a, tab, b])?.spaces.count, 2)
    }

    func testNothingSelected() {
        assertNil(FrameSnap.select(Rect(topLeftX: 10, topLeftY: 10, width: 40, height: 40), in: [a, b, c]))
        assertEquals(FrameSnap.hint(nil), "Esc to cancel")
        // Only the empty Desktop: nothing to focus there, so nothing to frame
        assertNil(FrameSnap.select(Rect(topLeftX: 0, topLeftY: 500, width: 1000, height: 500), in: [a, b, c]))
    }
}
