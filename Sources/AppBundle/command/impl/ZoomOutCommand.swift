import AppKit
import Common

struct ZoomOutCommand: Command {
    let args: ZoomOutCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        if let cameraRect = workspace.cameraRect {
            // From a rect camera: the smallest space that holds all of it
            let node = workspace.settleCandidates.filter { $0.fraction.insetBy(dx: -0.001, dy: -0.001).contains(cameraRect) }
                .min { $0.fraction.width * $0.fraction.height < $1.fraction.width * $1.fraction.height }?.node
            return .from(bool: workspace.changeCameraWithHistory {
                workspace.setCamera(node)
                return true
            })
        }
        guard let cameraRoot = workspace.cameraRoot else { return .fail }
        return .from(bool: workspace.changeCameraWithHistory {
            workspace.setCamera(cameraRoot.parent)
            return true
        })
    }
}
