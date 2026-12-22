import AppKit
import Common

struct GotoViewCommand: Command {
    let args: GotoViewCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    /// The camera moves to the saved view: a saved frame comes back as the same rect, a node falls back to its nearest
    /// surviving ancestor. Then the saved window gets focus if it is still there and on screen. An empty slot, or a view with nothing left, beeps and moves nothing
    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        let slot = args.slot.val
        guard let view = viewDisplayKey(workspace).flatMap({ StateStore.shared.state.views[$0]?[String(slot)] }) else {
            viewBeep()
            return .fail(io.err("View \(slot) is empty"))
        }
        let window = await liveWindow(of: view, in: workspace)
        guard workspace.changeCameraWithHistory({ workspace.applyCamera(path: view.path) }) else {
            viewBeep()
            return .fail(io.err("Nothing of view \(slot) is left"))
        }
        if let window, !workspace.windowsToPark.contains(window) {
            _ = window.focusWindow()
        } else {
            workspace.focusInsideCamera()
        }
        return .succ
    }
}

/// Unit tests swap it for a counter
@MainActor var viewBeep: @MainActor () -> Void = { NSSound.beep() }
