@testable import AppBundle
import Common
import XCTest

@MainActor
final class EvalCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParse() {
        testParseSingleCommandSucc("eval 'echo -- foo'", EvalCmdArgs(rawArgs: []).copy(\.shellExpr, .initialized("echo -- foo")))
        assertEquals(parseCommand("eval").errorOrNil, "ERROR: Argument '<aerospace-shell-expr>' is mandatory")
    }

    func testParseDashDash() {
        testParseSingleCommandSucc(
            "eval -- '--anything'",
            EvalCmdArgs(rawArgs: []).copy(\.shellExpr, .initialized("--anything")),
        )
        assertEquals(parseCommand("eval --").errorOrNil, "ERROR: Argument '<aerospace-shell-expr>' is mandatory")
    }

    func testRunSimpleCommand() async {
        let result = await parseCommand("eval 'false'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 1)
        assertEquals(result.stdout, [])
        assertEquals(result.stderr, [])
    }

    func testRunForwardsStdout() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        let result = await parseCommand("eval 'echo -- hello'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["hello"])
        assertEquals(result.stderr, [])
    }

    func testRunShellComposition() async {
        let result = await parseCommand("eval 'false || echo -- b'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["b"])
    }

    func testRunEmptyShellExpr() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        let result = await parseCommand("eval ''").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, [])
        assertEquals(result.stderr, [])
    }

    func testRunUnrecognizedSubcommand() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        let result = await parseCommand("eval 'no-such-command'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(result.stdout, [])
        assertEquals(result.stderr, ["Unrecognized subcommand 'no-such-command'"])
    }

    func testRunInnerParseFailureForwardsErrorAndExitCode() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        let result = await parseCommand("eval 'move'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(result.stdout, [])
        assertEquals(result.stderr, ["ERROR: Argument '\(CardinalDirection.unionLiteral)' is mandatory"])
    }

    func testRunRejectsInnerHelp() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        let result = await parseCommand("eval 'move --help'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(result.stdout, [])
        assertEquals(result.stderr, ["--help is not supported inside eval command"])
    }

    func testRunNestedEval() async {
        let result = await parseCommand("eval 'eval \"echo -- b\"'").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(result.stderr, ["Illegal eval (Tip: nested evals are forbidden)"])
        assertEquals(result.stdout, [])
    }
}
