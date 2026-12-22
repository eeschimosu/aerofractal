import AppKit
import Common

struct ArrangeCommand: Command {
    let args: ArrangeCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        return target.workspace.arrange() ? .succ : .fail(io.err("No floating windows on a shown Desktop to arrange"))
    }
}

extension Workspace {
    /// Docks every float (plan §2.6). Floats sort by centre x: those left of the Desktop's centre become columns left of
    /// it, the rest right of it, at most 3 columns per side, extra windows stacking as rows. The Desktop and the new
    /// columns share the Desktop's old weight equally. Nothing else moves
    @MainActor func arrange() -> Bool {
        guard let desktop = existingDesktop, let parent = desktop.parent as? TilingContainer, !desktop.floats.isEmpty else { return false }
        let canvas = canvasGeometry
        guard let desktopRect = canvas.frame(of: desktop)?.physical else { return false }
        let center = { (window: Window) in canvas.frame(of: window)?.physical.center ?? desktopRect.center }
        let floats = desktop.floats.sorted { (center($0).x, $0.windowId) < (center($1).x, $1.windowId) }
        let left = floats.filter { center($0).x < desktopRect.center.x }
        let right = floats.filter { center($0).x >= desktopRect.center.x }

        let host: TilingContainer
        if parent.orientation == .h && parent.layout == .tiles {
            host = parent
        } else if parent.children.count == 1 && parent.layout == .tiles {
            parent.changeOrientation(.h)
            host = parent
        } else {
            let index = desktop.ownIndex.orDie()
            let weight = parent.layout == .tiles ? desktop.getWeight(parent.orientation) : WEIGHT_AUTO
            host = TilingContainer.newHTiles(parent: parent, adaptiveWeight: weight, index: index)
            desktop.bind(to: host, adaptiveWeight: 1, index: 0)
        }
        let leftColumns = columns(left)
        let rightColumns = columns(right)
        let share = desktop.getWeight(.h) / CGFloat(leftColumns.count + rightColumns.count + 1)
        desktop.setWeight(.h, share)
        for column in leftColumns {
            bindColumn(column, to: host, index: desktop.ownIndex.orDie(), weight: share, center)
        }
        for (i, column) in rightColumns.enumerated() {
            bindColumn(column, to: host, index: desktop.ownIndex.orDie() + 1 + i, weight: share, center)
        }
        return true
    }
}

/// Up to 3 columns, left to right, from windows sorted by centre x. Extra windows stack in the nearest column
private func columns(_ sorted: [Window]) -> [[Window]] {
    let count = min(sorted.count, 3)
    guard count > 0 else { return [] }
    return (0 ..< count).map { i in Array(sorted[(i * sorted.count / count) ..< ((i + 1) * sorted.count / count)]) }
}

@MainActor
private func bindColumn(_ windows: [Window], to host: TilingContainer, index: Int, weight: CGFloat, _ center: (Window) -> CGPoint) {
    if let window = windows.singleOrNil() {
        window.bind(to: host, adaptiveWeight: weight, index: index)
        return
    }
    let column = TilingContainer.newVTiles(parent: host, adaptiveWeight: weight, index: index)
    for window in windows.sorted(by: { (center($0).y, $0.windowId) < (center($1).y, $1.windowId) }) {
        window.bind(to: column, adaptiveWeight: 1, index: INDEX_BIND_LAST)
    }
}
