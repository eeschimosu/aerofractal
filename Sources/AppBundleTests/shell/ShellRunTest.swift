@testable import AppBundle
import Common
import XCTest

@MainActor
final class ShellRunTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testOrFirstSucceeds_shortCircuits() async {
        let result = await parseCommand("true || echo -- b").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, [])
    }

    func testOrFirstFails_runsNext() async {
        let result = await parseCommand("false || echo -- b").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["b"])
    }

    func testOrAllFail_returnsLastExitCode() async {
        let result = await parseCommand("false || false || false").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 1)
    }

    func testOrChainStopsOnFirstSuccess() async {
        let result = await parseCommand("false || echo -- b || echo -- c").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["b"])
    }

    func testAndFirstFails_shortCircuits() async {
        let result = await parseCommand("false && echo -- b").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 1)
        assertEquals(result.stdout, [])
    }

    func testAndAllSucceed_returnsZero() async {
        let result = await parseCommand("true && echo -- b").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["b"])
    }

    func testAndChainStopsOnFirstFailure() async {
        let result = await parseCommand("echo -- b && false && echo -- c").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 1)
        assertEquals(result.stdout, ["b"])
    }

    func testAndReturnsLastSuccessExitCode() async {
        let result = await parseCommand("true && true && true").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
    }

    func testSeqRunsAllRegardlessOfExitCode() async {
        let result = await parseCommand("false; echo -- b").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["b"])
    }

    func testSeqReturnsLastCommandExitCode() async {
        let succThenFail = await parseCommand("true; false").cmdOrDie.run(.defaultEnv)
        assertEquals(succThenFail.exitCode.rawValue, 1)

        let failThenSucc = await parseCommand("false; true").cmdOrDie.run(.defaultEnv)
        assertEquals(failThenSucc.exitCode.rawValue, 0)
    }

    func testSeqConcatenatesStdout() async {
        let result = await parseCommand("echo -- foo; echo -- bar; echo -- baz").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["foo", "bar", "baz"])
    }

    func testPipeReturnsOnlyLastStdout() async {
        let result = await parseCommand("echo -- foo | echo -- bar").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["bar"])
    }

    func testPipeForwardsIntermediateStderr() async {
        let result = await parseCommand("echo --stderr -- err1 | echo -- out2").cmdOrDie.run(.defaultEnv)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(result.stdout, ["out2"])
        assertEquals(result.stderr, ["err1"])
    }

    func testPipePipefailReturnsRightmostNonZero() async {
        let leftFails = await parseCommand("false | true").cmdOrDie.run(.defaultEnv)
        assertEquals(leftFails.exitCode.rawValue, 1)

        let rightFails = await parseCommand("true | false").cmdOrDie.run(.defaultEnv)
        assertEquals(rightFails.exitCode.rawValue, 1)

        let allSucceed = await parseCommand("true | true").cmdOrDie.run(.defaultEnv)
        assertEquals(allSucceed.exitCode.rawValue, 0)
    }
}
