@testable import AppBundle
import Common
import XCTest

@MainActor
final class ListTreeCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParse() {
        testParseSingleCommandSucc("list-tree", ListTreeCmdArgs(rawArgs: []))
        testParseSingleCommandSucc("list-tree --all", ListTreeCmdArgs(rawArgs: []).copy(\.all, true))
        assertNil(parseCommand("list-tree --workspace 1").errorOrNil)
        assertEquals(parseCommand("list-tree --all --workspace 1").errorOrNil, "ERROR: Conflicting options: --all, --workspace")
    }

    func testFocusedWindowMarker() async {
        _ = SelectionFixture()
        assertEquals(await listTree("list-tree"), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11 \(app)",
            "  └ v_tiles",
            "    ├ window 12 \(app) *",
            "    └ h_tiles",
            "      ├ window 13 \(app)",
            "      └ window 14 \(app)",
        ])
    }

    func testSelectionMarker() async {
        _ = SelectionFixture()
        _ = await parseCommand("focus parent").cmdOrDie.run(.defaultEnv)
        assertEquals(await listTree("list-tree"), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11 \(app)",
            "  └ v_tiles S",
            "    ├ window 12 \(app) *",
            "    └ h_tiles",
            "      ├ window 13 \(app)",
            "      └ window 14 \(app)",
        ])
        _ = await parseCommand("focus parent").cmdOrDie.run(.defaultEnv)
        assertEquals(await listTree("list-tree").prefix(2), ["workspace 1", "└ h_tiles S"])
    }

    func testCameraAndParkedMarkers() async {
        let fixture = SelectionFixture()
        assertTrue(fixture.missive.focusWindow())
        _ = await parseCommand("zoom-in").cmdOrDie.run(.defaultEnv)
        _ = await parseCommand("zoom-in").cmdOrDie.run(.defaultEnv)
        assertEquals(await listTree("list-tree"), [
            "workspace 1",
            "└ h_tiles",
            "  ├ window 11 \(app) ~",
            "  └ v_tiles",
            "    ├ window 12 \(app) ~",
            "    └ h_tiles C",
            "      ├ window 13 \(app)",
            "      └ window 14 \(app) *",
        ])
    }

    func testDesktopAndOtherWorkspace() async {
        _ = SelectionFixture()
        TestWindow.new(id: 15, parent: Workspace.get(byName: "1").desktop)
        TestWindow.new(id: 21, parent: Workspace.get(byName: "2").rootTilingContainer)
        assertEquals(await listTree("list-tree").suffix(2), ["  └ desktop", "    └ window 15 \(app)"])
        assertEquals(await listTree("list-tree --workspace 2"), [
            "workspace 2",
            "└ h_tiles",
            "  └ window 21 \(app)",
        ])
        let all = await listTree("list-tree --all")
        assertTrue(all.contains("workspace 1") && all.contains("workspace 2"))
    }

    private var app: String { TestApp.shared.name ?? "" }

    private func listTree(_ command: String) async -> [String] {
        let result = await parseCommand(command).cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stderr, [])
        return result.stdout
    }
}
