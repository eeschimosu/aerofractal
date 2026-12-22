@testable import AppBundle
import Common
import XCTest

@MainActor
final class SplitFinderTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    private let appId = TestApp.shared.rawAppBundleId!

    func testNextFinderWindowDocksOnTheRightOfTheFocusedDockedWindow() {
        assertNil(parseCommand("split-finder").errorOrNil)
        let workspace = focus.workspace
        TestWindow.new(id: 11, parent: workspace.rootTilingContainer)
        let desktop = workspace.desktop // root h [11, Desktop]
        let intent = SplitFinderIntent()
        intent.arm(beside: 11, workspace: workspace, bundleId: appId)

        let finder = TestWindow.new(id: 20, parent: desktop)
        assertTrue(intent.windowDetected(finder))
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(11), .window(20), .desktop([])])]))
        let orientation = workspace.rootTilingContainer.orientation
        assertEquals(Window.get(byId: 11)!.getWeight(orientation), Window.get(byId: 20)!.getWeight(orientation))

        // Cleared on use: the next window floats
        let next = TestWindow.new(id: 21, parent: desktop)
        assertFalse(intent.windowDetected(next))
        assertTrue(next.parent === desktop)
    }

    func testIntentExpiresAndNothingDockedUsesTheScreenEdge() {
        let workspace = focus.workspace
        let desktop = workspace.desktop // root [Desktop]
        var now = ContinuousClock.now
        let intent = SplitFinderIntent(now: { now })

        intent.arm(beside: nil, workspace: workspace, bundleId: appId)
        now += SplitFinderIntent.lifetime + .milliseconds(1)
        let late = TestWindow.new(id: 20, parent: desktop)
        assertFalse(intent.windowDetected(late))
        assertTrue(late.parent === desktop)

        intent.arm(beside: nil, workspace: workspace, bundleId: appId)
        now += .seconds(1)
        let onTime = TestWindow.new(id: 21, parent: desktop)
        assertTrue(intent.windowDetected(onTime))
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.desktop([.window(20)]), .window(21)])]))
    }

    func testAFocusedExistingFloatDocksAndADockedOneEndsTheIntent() {
        let workspace = focus.workspace
        TestWindow.new(id: 11, parent: workspace.rootTilingContainer)
        let desktop = workspace.desktop // root h [11, Desktop [20]]
        let existing = TestWindow.new(id: 20, parent: desktop)
        let intent = SplitFinderIntent()

        intent.arm(beside: 11, workspace: workspace, bundleId: appId)
        assertTrue(intent.windowFocused(existing))
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(11), .window(20), .desktop([])])]))

        // Already docked: the intent ends and nothing moves, so a later new window floats
        intent.arm(beside: 11, workspace: workspace, bundleId: appId)
        assertFalse(intent.windowFocused(existing))
        assertFalse(intent.windowDetected(TestWindow.new(id: 21, parent: desktop)))
        assertEquals(workspace.layoutDescription, .workspace([.h_tiles([.window(11), .window(20), .desktop([.window(21)])])]))
    }
}
