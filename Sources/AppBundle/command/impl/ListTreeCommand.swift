import AppKit
import Common

struct ListTreeCommand: Command {
    let args: ListTreeCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        let workspaces: [Workspace]
        if args.all {
            workspaces = Workspace.all
        } else {
            guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
            workspaces = [target.workspace]
        }
        return .succ(io.out(workspaces.flatMap { $0.treeLines(focusedWindow: focus.windowOrNil) }))
    }
}

extension Workspace {
    @MainActor func treeLines(focusedWindow: Window?) -> [String] {
        let roots: [TreeNode] = [rootTilingContainer] + (existingDesktop?.takeIf(\.isHidden).map { [$0] } ?? [])
        let selection = focusedWindow.flatMap { $0.nodeWorkspace === self ? effectiveSelection(focusedWindow: $0) : nil }
        let ctx = TreeLinesContext(focusedWindow: focusedWindow, selection: selection, camera: cameraRoot, parked: windowsToPark.toSet())
        return ["workspace \(name)"] + roots.enumerated().flatMap { i, node in
            node.treeLines(prefix: "", isLast: i == roots.count - 1, ctx)
        }
    }
}

private struct TreeLinesContext {
    let focusedWindow: Window?
    let selection: TreeNode?
    let camera: TreeNode?
    let parked: Set<Window>
}

extension TreeNode {
    @MainActor fileprivate func treeLines(prefix: String, isLast: Bool, _ ctx: TreeLinesContext) -> [String] {
        let line = prefix + (isLast ? "└ " : "├ ") + ([treeLabel] + treeMarkers(ctx)).joined(separator: " ")
        let childPrefix = prefix + (isLast ? "  " : "│ ")
        return [line] + children.enumerated().flatMap { i, child in
            child.treeLines(prefix: childPrefix, isLast: i == children.count - 1, ctx)
        }
    }

    @MainActor private var treeLabel: String {
        switch nodeCases {
            case .window(let window): ["window", String(window.windowId), window.app.name].compactMap { $0 }.joined(separator: " ")
            case .tilingContainer(let container): toLayoutString(tc: container)
            case .desktop(let desktop): desktop.isHidden ? "desktop (hidden)" : "desktop"
            case .workspace(let workspace): "workspace \(workspace.name)"
            case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer,
                 .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer: String(describing: type(of: self))
        }
    }

    /// Markers, in order: `C` camera root, `S` selection, `*` focused window, `~` parked
    @MainActor private func treeMarkers(_ ctx: TreeLinesContext) -> [String] {
        var result: [String] = []
        if self === ctx.camera { result.append("C") }
        if self === ctx.selection { result.append("S") }
        if self === ctx.focusedWindow { result.append("*") }
        if let window = self as? Window, ctx.parked.contains(window) { result.append("~") }
        return result
    }
}
