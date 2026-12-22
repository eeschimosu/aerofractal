import AppKit
import Common

struct ZoomForwardCommand: Command {
    let args: ZoomForwardCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        return .from(bool: workspace.stepCameraHistory(1))
    }
}
