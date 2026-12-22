@testable import AppBundle
import Common
import XCTest

@MainActor
private final class RecordingMotion: SeamMotion {
    var log: [String] = []
    var lastTargets: [UInt32: Rect] = [:]
    func begin(_: Workspace, targets: [UInt32: Rect]) { log.append("begin"); lastTargets = targets }
    func retarget(_: Workspace, targets: [UInt32: Rect]) { log.append("retarget"); lastTargets = targets }
    func end(_: Workspace, commit: Bool) { log.append("end \(commit)") }
}

private final class FakeClock: @unchecked Sendable {
    var now = ContinuousClock.now
}

/// `SelectionFixture`: Ghostty 11 | (Chrome 12 / (Obsidian 13 | Missive 14)), laid out with TreeGeometryTest's gaps
@MainActor
final class SeamTest: XCTestCase {
    private var savedMotion: (any SeamMotion)!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        config.gaps = Gaps(inner: .init(vertical: 8, horizontal: 10), outer: .init(left: 5, bottom: 6, top: 7, right: 9))
        savedMotion = SeamController.shared.motion
    }

    override func tearDown() async throws {
        SeamController.shared.motion = savedMotion
        currentlyManipulatedWithMouseWindowId = nil
    }

    private func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Rect {
        Rect(topLeftX: x, topLeftY: y, width: w, height: h)
    }

    /// Every tiled node with its weight along its parent's orientation
    private func weights(_ node: TreeNode) -> [ObjectIdentifier: CGFloat] {
        var result: [ObjectIdentifier: CGFloat] = [:]
        for child in node.children {
            if let parent = child.parent as? TilingContainer { result[ObjectIdentifier(child)] = child.getWeight(parent.orientation) }
            result.merge(weights(child)) { a, _ in a }
        }
        return result
    }

    func testSeamsOfSelectionFixture() async throws {
        let f = SelectionFixture()
        try await f.workspace.layoutWorkspace()
        let seams = f.workspace.seams
        assertEquals(seams.map(\.rect), [
            r(953, 7, 10, 1066), // 11 | (12 / (13 | 14))
            r(963, 536, 948, 8), // 12 / (13 | 14)
            r(1432, 544, 10, 529), // 13 | 14
        ])
        assertEquals(seams.map(\.orientation), [.h, .v, .h])
        assertTrue(seams[0].before === Window.get(byId: 11) && seams[0].after === f.vTiles)
        assertTrue(seams[1].before === f.chrome && seams[1].after === f.innerHTiles)
        assertTrue(seams[2].before === Window.get(byId: 13) && seams[2].after === f.missive)
    }

    func testCameraLimitsSeams() async throws {
        let f = SelectionFixture()
        f.workspace.setCamera(f.innerHTiles)
        try await f.workspace.layoutWorkspace()
        let seams = f.workspace.seams
        assertEquals(seams.count, 1)
        assertTrue(seams[0].before === Window.get(byId: 13) && seams[0].after === f.missive)
    }

    func testTabGroupHasNoSeams() async throws {
        let f = SelectionFixture()
        f.innerHTiles.layout = .tabs
        try await f.workspace.layoutWorkspace()
        assertEquals(f.workspace.seams.map(\.rect), [r(953, 7, 10, 1066), r(963, 536, 948, 8)])
    }

    func testOwnFrameApplyIsNotAUserResize() async throws {
        let clock = FakeClock()
        let frames = ExpectedFrames(now: { clock.now })
        let window = TestWindow.new(id: 21, parent: focus.workspace.rootTilingContainer)
        let applied = r(100, 50, 800, 600)

        frames.record(21, topLeft: applied.topLeftCorner, size: applied.size)
        window.setAxFrame(applied.topLeftCorner, applied.size) // our layout, then its kAXResized echo
        assertTrue(try await isOwnFrameEcho(window, frames: frames))
        assertTrue(frames.isEcho(21, r(101, 51, 799, 601))) // within 2 pt
        assertEquals(frames.isEcho(22, applied), false)

        clock.now += .milliseconds(499)
        assertTrue(frames.isEcho(21, applied))
        clock.now += .milliseconds(1)
        assertEquals(frames.isEcho(21, applied), false)
        assertEquals(frames.isRecent(21), false)

        frames.record(21, topLeft: CGPoint(x: 10, y: 20), size: nil) // a move-only apply, e.g. parking
        assertTrue(frames.isEcho(21, r(10, 20, 123, 456)))
    }

    func testUserResizeAfterOwnApplyIsSeen() async throws {
        let clock = FakeClock()
        let frames = ExpectedFrames(now: { clock.now })
        let window = TestWindow.new(id: 21, parent: focus.workspace.rootTilingContainer)
        let applied = r(100, 50, 800, 600)

        frames.record(21, topLeft: applied.topLeftCorner, size: applied.size)
        window.setAxFrame(applied.topLeftCorner, applied.size)
        assertTrue(try await isOwnFrameEcho(window, frames: frames))

        clock.now += .milliseconds(10) // well inside the lifetime: only the rect decides
        window.setAxFrame(nil, CGSize(width: 900, height: 600)) // the user drags the right edge
        assertEquals(try await isOwnFrameEcho(window, frames: frames), false)
        window.setAxFrame(CGPoint(x: 60, y: 50), CGSize(width: 940, height: 600)) // then the left edge
        assertEquals(try await isOwnFrameEcho(window, frames: frames), false)
    }

    func testSeamDragChangesExactlyTwoWeights() async throws {
        let f = SelectionFixture()
        try await f.workspace.layoutWorkspace()
        let motion = RecordingMotion()
        SeamController.shared.motion = motion
        let before = weights(f.workspace)
        let ghostty = try XCTUnwrap(Window.get(byId: 11))
        let seam = f.workspace.seams[0]

        let start = seam.rect.center
        SeamController.shared.beginDrag(seam, in: f.workspace, at: start)
        let moved = SeamController.shared.dragMoved(to: start + CGPoint(x: 60, y: 300))
        SeamController.shared.endDrag(at: start + CGPoint(x: 100, y: 300))

        var expected = before
        expected[ObjectIdentifier(ghostty)] = before[ObjectIdentifier(ghostty)]! + 100
        expected[ObjectIdentifier(f.vTiles)] = before[ObjectIdentifier(f.vTiles)]! - 100
        assertEquals(weights(f.workspace), expected)
        assertEquals(moved, r(1013, 7, 10, 1066))
        assertEquals(motion.log, ["begin", "retarget", "retarget", "end true"])
        assertEquals(motion.lastTargets[11], r(5, 7, 1048, 1066))
        assertEquals(motion.lastTargets[12], r(1063, 7, 848, 529))
        assertTrue(SeamController.shared.drag == nil)
    }

    /// Review of #20: the seam's mouse-up goes to our panel, not the global mouse-up monitor. If anything marked a
    /// window as manipulated during the drag, the drag's end must clear it, or that window stays frozen
    func testSeamDragEndResetsManipulatedWindow() async throws {
        let f = SelectionFixture()
        try await f.workspace.layoutWorkspace()
        SeamController.shared.motion = RecordingMotion()
        let seam = f.workspace.seams[0]

        SeamController.shared.beginDrag(seam, in: f.workspace, at: seam.rect.center)
        currentlyManipulatedWithMouseWindowId = 11
        SeamController.shared.endDrag(at: seam.rect.center + CGPoint(x: 40, y: 0))

        assertEquals(currentlyManipulatedWithMouseWindowId, nil)
        assertTrue(SeamController.shared.drag == nil)
    }

    func testSeamDragKeepsMinimumWidth() async throws {
        let f = SelectionFixture()
        try await f.workspace.layoutWorkspace()
        SeamController.shared.motion = RecordingMotion()
        let seam = f.workspace.seams[2] // 13 | 14, 469 pt each
        let sum = seam.before.getWeight(.h) + seam.after.getWeight(.h)

        SeamController.shared.beginDrag(seam, in: f.workspace, at: seam.rect.center)
        SeamController.shared.endDrag(at: seam.rect.center + CGPoint(x: -5000, y: 0))
        try await f.workspace.layoutWorkspace()
        assertEquals(seam.before.lastAppliedLayoutPhysicalRect?.width, 120)
        assertEquals(seam.before.getWeight(.h) + seam.after.getWeight(.h), sum)

        let again = f.workspace.seams[2]
        SeamController.shared.beginDrag(again, in: f.workspace, at: again.rect.center)
        SeamController.shared.endDrag(at: again.rect.center + CGPoint(x: 5000, y: 0))
        try await f.workspace.layoutWorkspace()
        assertEquals(again.after.lastAppliedLayoutPhysicalRect?.width, 120)
        assertEquals(again.before.getWeight(.h) + again.after.getWeight(.h), sum)
    }

    func testSeamBetweenDesktopAndWindow() async throws {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let desktop = workspace.desktop
        TestWindow.new(id: 2, parent: desktop, rect: r(1200, 100, 400, 300))
        try await workspace.layoutWorkspace()
        let seams = workspace.seams
        assertEquals(seams.count, 1) // the float inside the Desktop has none
        assertTrue(seams[0].before === window && seams[0].after === desktop)
        assertEquals(seams[0].orientation, .h)

        SeamController.shared.motion = RecordingMotion()
        let windowWeight = window.getWeight(.h)
        let desktopWeight = desktop.getWeight(.h)
        SeamController.shared.beginDrag(seams[0], in: workspace, at: seams[0].rect.center)
        SeamController.shared.endDrag(at: seams[0].rect.center + CGPoint(x: 100, y: 0))
        assertEquals(window.getWeight(.h), windowWeight + 100)
        assertEquals(desktop.getWeight(.h), desktopWeight - 100)
    }

    /// No stage (no presenter in tests): the drag runs on the fallback, and a mouse-up that comes before
    /// `beginInteractive` returns is applied after it
    func testStageSeamMotionFallsBackAndKeepsEarlyMouseUp() async throws {
        let f = SelectionFixture()
        try await f.workspace.layoutWorkspace()
        let fallback = RecordingMotion()
        let motion = StageSeamMotion(fallback: fallback)
        SeamController.shared.motion = motion
        let seam = f.workspace.seams[0]

        SeamController.shared.beginDrag(seam, in: f.workspace, at: seam.rect.center)
        SeamController.shared.endDrag(at: seam.rect.center + CGPoint(x: 40, y: 0))
        await motion.starting?.value
        assertEquals(fallback.log, ["begin", "end true"])

        let again = f.workspace.seams[0]
        SeamController.shared.beginDrag(again, in: f.workspace, at: again.rect.center)
        await motion.starting?.value
        SeamController.shared.endDrag(at: again.rect.center + CGPoint(x: 40, y: 0))
        assertEquals(fallback.log, ["begin", "end true", "begin", "retarget", "end true"])
    }

    func testStaleSeamIsIgnored() async throws {
        let f = SelectionFixture()
        try await f.workspace.layoutWorkspace()
        SeamController.shared.motion = RecordingMotion()
        let seam = f.workspace.seams[2]
        f.missive.unbindFromParent()
        SeamController.shared.beginDrag(seam, in: f.workspace, at: seam.rect.center)
        assertTrue(SeamController.shared.drag == nil)
    }
}
