@testable import AppBundle
import Common
import XCTest

@MainActor
final class FocusParentChildTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParse() {
        testParseSingleCommandSucc("focus parent", FocusCmdArgs(rawArgs: [], treeLevel: .parent))
        testParseSingleCommandSucc("focus child", FocusCmdArgs(rawArgs: [], treeLevel: .child))
        assertEquals(parseCommand("focus parent --ignore-floating").errorOrNil, "(parent|child) is incompatible with other options")
        assertEquals(parseCommand("focus parent --wrap-around").errorOrNil, "(parent|child) is incompatible with other options")
        assertTrue(parseCommand("focus sideways").errorOrNil?.contains("Possible values: (left|down|up|right|dfs-next|dfs-prev|parent|child)") == true)
        assertNil(parseCommand("focus left").errorOrNil)
        assertNil(parseCommand("focus dfs-next").errorOrNil)
    }

    func testParentThenChildWalksTheTree() async {
        let f = SelectionFixture()
        assertNil(f.workspace.selection)

        await run("focus parent")
        assertTrue(f.workspace.selection === f.vTiles)
        await run("focus parent")
        assertTrue(f.workspace.selection === f.root)
        await run("focus parent")
        assertTrue(f.workspace.selection === f.root)

        await run("focus child")
        assertTrue(f.workspace.selection === f.vTiles)
        await run("focus child")
        assertNil(f.workspace.selection)
        await run("focus child")
        assertNil(f.workspace.selection)
        assertEquals(focus.windowOrNil?.windowId, 12)
    }

    func testChildFollowsTheFocusedWindow() async {
        let f = SelectionFixture()
        check(f.missive.focusWindow())
        await run("focus parent")
        await run("focus parent")
        await run("focus parent")
        assertTrue(f.workspace.selection === f.root)
        await run("focus child")
        assertTrue(f.workspace.selection === f.vTiles)
        await run("focus child")
        assertTrue(f.workspace.selection === f.innerHTiles)
        await run("focus child")
        assertNil(f.workspace.selection)
    }

    func testFocusChangeResetsSelection() async {
        let f = SelectionFixture()
        await run("focus parent")
        assertTrue(f.workspace.selection === f.vTiles)
        await run("focus left")
        assertEquals(focus.windowOrNil?.windowId, 11)
        assertNil(f.workspace.selection)
    }

    func testSelectionOfAnotherBranchIsIgnored() async {
        let f = SelectionFixture()
        f.workspace.selection = f.innerHTiles
        assertNil(f.workspace.effectiveSelection(focusedWindow: f.chrome))
        await run("focus parent")
        assertTrue(f.workspace.selection === f.vTiles)
    }

    func testFloatSelectsItsDesktop() async {
        let workspace = Workspace.get(byName: name)
        let window = TestWindow.new(id: 1, parent: workspace.desktop)
        check(window.focusWindow())
        let result = await parseCommand("focus parent").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertTrue(workspace.selection === workspace.desktop)
    }

    private func run(_ command: String) async {
        let result = await parseCommand(command).cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
    }
}
