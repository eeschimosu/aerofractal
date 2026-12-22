import AppKit
import Common

struct FlattenWorkspaceTreeCommand: Command {
    let args: FlattenWorkspaceTreeCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache: Bool = true

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        let root = workspace.rootTilingContainer
        for window in root.dockedWindowsRecursive {
            window.bind(to: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        }
        if let desktop = root.desktopRecursive, desktop.parent !== root {
            desktop.bind(to: root, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        }
        return .succ
    }
}
