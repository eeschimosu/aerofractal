@testable import AppBundle
import Common
import XCTest

@MainActor
final class DontArrangeCommandTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        StateStore.shared.update { $0.dontArrange = [] }
    }

    override func tearDown() async throws {
        StateStore.shared.update { $0.dontArrange = [] }
        for child in macosPopupWindowsContainer.children { child.unbindFromParent() }
    }

    func testWindowsLeaveTheLayout() async throws {
        let workspace = Workspace.get(byName: name)
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let rect = Rect(topLeftX: 300, topLeftY: 300, width: 400, height: 300)
        TestWindow.new(id: 2, parent: workspace.desktop, rect: rect).placeFloat(at: rect)
        assertTrue(Window.get(byId: 1)!.focusWindow())
        let bundleId = try XCTUnwrap(TestApp.shared.rawAppBundleId)

        assertEquals(await parseCommand("dont-arrange").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 0)
        assertEquals(StateStore.shared.state.dontArrange, [bundleId])
        StateStore.shared.flush()
        assertEquals(StateStore(url: StateStore.shared.url).state.dontArrange, [bundleId]) // persisted
        assertEquals(macosPopupWindowsContainer.children.compactMap { ($0 as? Window)?.windowId }.sorted(), [1, 2])
        assertEquals(workspace.rootTilingContainer.dockedWindowsRecursive, [])
        assertEquals(workspace.floats, [])
        assertTrue(newWindowBindingData(.window, workspace, appBundleId: bundleId).parent === macosPopupWindowsContainer)
        assertTrue(newWindowBindingData(.window, workspace, appBundleId: "other.app").parent === workspace.desktop)

        assertEquals(await parseCommand("dont-arrange --app \(bundleId) --off").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 0)
        assertEquals(StateStore.shared.state.dontArrange, [])
        assertEquals(workspace.floats.map(\.windowId).sorted(), [1, 2])
        assertEquals(macosPopupWindowsContainer.children.count, 0)
    }

    func testParkedFloatComesBackToItsPlacement() async throws {
        let workspace = Workspace.get(byName: name)
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        let rect = Rect(topLeftX: 300, topLeftY: 300, width: 400, height: 300)
        let float = TestWindow.new(id: 2, parent: workspace.desktop, rect: rect)
        float.placeFloat(at: rect)
        assertTrue(Window.get(byId: 1)!.focusWindow())
        assertTrue(workspace.hideDesktop())
        float.lastAppliedLayoutPhysicalRect = nil // what parking does to a float
        float.setAxFrame(CGPoint(x: 1919, y: 1079), nil)
        // A hidden Desktop's floats are placed in the visible rect
        let expected = try XCTUnwrap(float.floatPlacement).rect(in: workspace.workspaceMonitor.visibleRect)

        assertEquals(await parseCommand("dont-arrange --app \(TestApp.shared.rawAppBundleId!)").cmdOrDie.run(.defaultEnv).exitCode.rawValue, 0)
        assertTrue(float.parent === macosPopupWindowsContainer)
        assertTrue(try await float.getAxRect(.cancellable)!.isClose(to: expected, tolerance: 0.001))
    }

    func testMenuUnticksAnAppWhoseWindowsLeftTheTree() async {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        assertTrue(window.focusWindow())
        let bundleId = TestApp.shared.rawAppBundleId!
        await parseCommand("dont-arrange").cmdOrDie.run(.defaultEnv)
        assertTrue(window.parent === macosPopupWindowsContainer) // out of the tree, so never focused

        updateLayoutMenu(frontApp: (bundleId: bundleId, name: "Test App"))
        assertEquals(LayoutMenuState.shared.focusedAppBundleId, bundleId)
        assertTrue(LayoutMenuState.shared.isDontArrange) // ticked, and still offered for unticking
        await parseCommand("dont-arrange --app \(bundleId) --off").cmdOrDie.run(.defaultEnv)
        updateLayoutMenu(frontApp: (bundleId: bundleId, name: "Test App"))
        assertFalse(LayoutMenuState.shared.isDontArrange)
    }
}
