@testable import AppBundle
import Common
import XCTest

@MainActor
final class MoveNodeToMonitorCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParse() {
        testParseSingleCommandSucc("move-node-to-monitor next", MoveNodeToMonitorCmdArgs(target: .relative(.next)))
        testParseSingleCommandSucc("move-node-to-monitor --fail-if-noop main", MoveNodeToMonitorCmdArgs(target: .patterns([.main])).copy(\.failIfNoop, true))
        assertEquals(parseCommand("move-node-to-monitor --fail-if-noop next").errorOrNil, "--fail-if-noop is incompatible with (left|down|up|right|next|prev)")
        assertEquals(parseCommand("move-node-to-monitor --fail-if-noop left").errorOrNil, "--fail-if-noop is incompatible with (left|down|up|right|next|prev)")
    }

    func testParseDashDash() {
        testParseSingleCommandSucc("move-node-to-monitor -- next", MoveNodeToMonitorCmdArgs(target: .patterns([.pattern("next")!])))
        testParseSingleCommandSucc(
            "move-node-to-monitor -- main 2",
            MoveNodeToMonitorCmdArgs(target: .patterns([.main, .sequenceNumber(2)])),
        )
        testParseSingleCommandSucc(
            "move-node-to-monitor --fail-if-noop -- next",
            MoveNodeToMonitorCmdArgs(target: .patterns([.pattern("next")!])).copy(\.failIfNoop, true),
        )
        assertEquals(parseCommand("move-node-to-monitor --").errorOrNil, "ERROR: Argument \'(left|down|up|right|next|prev|<monitor-pattern>)\' is mandatory")
    }

    func testMonitorPatternErrors() {
        assertEquals(parseMonitorDescription(""), .failure("Empty string is an illegal monitor description"))
        assertEquals(parseMonitorDescription("0"), .failure("Monitor sequence numbers uses 1-based indexing. Values less than 1 are illegal"))
    }

    func testMoveWindowToWorkspace() {
        let workspaceA = Workspace.get(byName: "a")
        let window = TestWindow.new(id: 1, parent: workspaceA.rootTilingContainer)
        assertTrue(window.focusWindow())

        let io = CmdIoImpl()
        assertEquals(moveWindowToWorkspace(window, Workspace.get(byName: "b"), io, focusFollowsWindow: false, failIfNoop: false), .succ)
        assertTrue(workspaceA.isEffectivelyEmpty)
        assertEquals((Workspace.get(byName: "b").rootTilingContainer.children.singleOrNil() as? Window)?.windowId, 1)
        assertEquals(focus.workspace.name, "a")
        assertEquals(io.stderr, [])
    }

    func testMoveWindowToWorkspaceKeepsFloating() {
        let workspaceA = Workspace.get(byName: "a")
        let window = TestWindow.new(id: 1, parent: workspaceA.desktop)
        assertTrue(window.focusWindow())

        assertEquals(moveWindowToWorkspace(window, Workspace.get(byName: "b"), CmdIoImpl(), focusFollowsWindow: false, failIfNoop: false), .succ)
        assertTrue(workspaceA.isEffectivelyEmpty)
        assertEquals((Workspace.get(byName: "b").desktop.children.singleOrNil() as? Window)?.windowId, 1)
    }

    func testMoveWindowToWorkspaceFocusFollowsWindow() {
        let window = TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        assertTrue(window.focusWindow())

        assertEquals(moveWindowToWorkspace(window, Workspace.get(byName: "b"), CmdIoImpl(), focusFollowsWindow: true, failIfNoop: false), .succ)
        assertEquals(focus.workspace.name, "b")
        assertEquals(focus.windowOrNil?.windowId, 1)
    }

    func testMoveWindowToWorkspaceNoop() {
        let workspaceA = Workspace.get(byName: "a")
        let window = TestWindow.new(id: 1, parent: workspaceA.rootTilingContainer)

        let io = CmdIoImpl()
        assertEquals(moveWindowToWorkspace(window, workspaceA, io, focusFollowsWindow: false, failIfNoop: false), .succ)
        assertEquals(io.stderr.count, 1)
        assertTrue(io.stderr.first?.contains("already belongs to workspace 'a'") == true)

        let failingIo = CmdIoImpl()
        assertEquals(moveWindowToWorkspace(window, workspaceA, failingIo, focusFollowsWindow: false, failIfNoop: true), .fail)
        assertEquals(failingIo.stderr, [])
        assertEquals(workspaceA.rootTilingContainer.children.count, 1)
    }
}
