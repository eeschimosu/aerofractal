import AppKit
import Common

struct ZoomSiblingCommand: Command {
    let args: ZoomSiblingCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    /// The camera to the next or previous sibling of the camera node, wrapping. Siblings without a window to focus
    /// (an empty Desktop) are skipped. Nothing happens at the root
    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        guard let cameraRoot = workspace.cameraRoot, let siblings = cameraRoot.parent?.children, let index = cameraRoot.ownIndex else {
            return .fail
        }
        let step = args.next ? 1 : -1
        let count = siblings.count
        let candidates = (1 ..< max(count, 1)).lazy.map { siblings[((index + step * $0) % count + count) % count] }
        guard let sibling = candidates.first(where: { $0.mostRecentWindowRecursive != nil }) else { return .fail }
        _ = workspace.changeCameraWithHistory {
            workspace.setCamera(sibling)
            return true
        }
        workspace.focusInsideCamera()
        return .succ
    }
}
