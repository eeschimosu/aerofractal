import AppKit
import Common

extension Workspace {
    @MainActor var selectionCeiling: TreeNode { cameraNode }

    /// From `window` up to `selectionCeiling`. Empty if `window` isn't tiled under the ceiling
    @MainActor func selectionPath(from window: Window) -> [TreeNode] {
        let path = window.parentsWithSelf
        guard let ceilingIndex = path.firstIndex(where: { $0 === selectionCeiling }) else { return [] }
        return Array(path[...ceilingIndex])
    }

    /// The selected container, or nil when the selection is the focused window itself
    @MainActor func effectiveSelection(focusedWindow: Window) -> TreeNode? {
        guard let selection, selectionPath(from: focusedWindow).dropFirst().contains(where: { $0 === selection }) else { return nil }
        return selection
    }
}

@MainActor func moveSelection(_ level: FocusTreeLevel, _ target: LiveFocus, _ io: CmdIo) -> BinaryExitCode {
    guard let window = target.windowOrNil else { return .fail(io.err(noWindowIsFocused)) }
    let workspace = target.workspace
    let path = workspace.selectionPath(from: window)
    if path.isEmpty { return .fail(io.err("focus \(level.rawValue) works only for tiling windows")) }
    let index = workspace.effectiveSelection(focusedWindow: window).flatMap { s in path.firstIndex { $0 === s } } ?? 0
    let newIndex = switch level {
        case .parent: min(index + 1, path.count - 1)
        case .child: max(index - 1, 0)
    }
    workspace.selection = newIndex == 0 ? nil : path[newIndex]
    return .succ
}
