import AppKit
import Common

struct ZoomInCommand: Command {
    let args: ZoomInCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        if args.desktop {
            guard let desktop = workspace.existingDesktop, !desktop.isHidden else {
                return .fail(io.err("The Desktop is hidden"))
            }
            // Focus goes onto the Desktop, or the camera would widen back to the focused docked window
            guard let float = desktop.mostRecentWindowRecursive else {
                return .fail(io.err("The Desktop has no windows"))
            }
            if workspace.cameraRoot !== desktop { _ = float.focusWindow() }
            return .from(bool: workspace.toggleCamera(desktop))
        }
        guard let window = target.windowOrNil else {
            return .fail(io.err(noWindowIsFocused))
        }
        if args.window {
            if workspace.cameraRoot !== window { _ = window.focusWindow() }
            return .from(bool: workspace.toggleCamera(window))
        }
        return .from(bool: workspace.changeCameraWithHistory { workspace.zoomIn(toward: window) })
    }
}

extension Workspace {
    /// Camera to `node` (plan §2.6). If the camera is already there, back one step in the history
    @MainActor func toggleCamera(_ node: TreeNode) -> Bool {
        guard node.nodeWorkspace === self, isInTilingTree(node) else { return false }
        if cameraRoot === node {
            if stepCameraHistory(-1), cameraRoot !== node { return true }
            return changeCameraWithHistory {
                setCamera(nil)
                return true
            }
        }
        return changeCameraWithHistory {
            setCamera(node)
            return true
        }
    }

    @MainActor private func isInTilingTree(_ node: TreeNode) -> Bool {
        let root = rootTilingContainer
        return node.parentsWithSelf.contains { $0 === root }
    }
}
