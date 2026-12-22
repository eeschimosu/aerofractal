import AppKit
import Common

/// One display's collapsed tiles at rest
struct CollapsedDisplay {
    let monitorId: Int
    let workspace: Workspace
    let tiles: [CollapsedTile]
}

/// Draws the collapsed tiles. Fakeable so the controller runs without a window server
@MainActor
protocol CollapsePresenter: AnyObject {
    /// Every display's tiles, replacing what was shown. A display missing from the list shows nothing
    func show(_ displays: [CollapsedDisplay])
    func hideAll()
}

/// Collapsed windows at rest (spec §Nesting): re-evaluated after every refresh from the layout, hidden while the stage
/// moves pictures, like the seams. A click on a tile is a camera move onto it, where its windows re-lay out at their new
/// size and so stop being collapsed (film 1:39)
@MainActor
final class CollapseController {
    static let shared = CollapseController()

    var presenter: any CollapsePresenter = CollapsedPanelPresenter()
    /// Windows shown as tiles at the last rest. Their real windows are parked, so the stage must not cut their
    /// pictures out of a display shot
    private(set) var collapsedAtRest: Set<UInt32> = []

    private init() {}

    func refresh() {
        guard TrayMenuModel.shared.isEnabled, !isLayoutFrozen else {
            presenter.hideAll()
            return
        }
        let displays = monitors.map { monitor in
            let workspace = monitor.activeWorkspace
            return CollapsedDisplay(monitorId: monitor.monitorAppKitNsScreenScreensId, workspace: workspace, tiles: workspace.collapsedTiles)
        }
        collapsedAtRest = Set(displays.flatMap { $0.tiles.flatMap(\.windowIds) })
        presenter.show(displays)
    }

    /// An icon tile takes a single click, a lined group a double-click
    func clicked(_ tile: CollapsedTile, in workspace: Workspace, clickCount: Int) {
        let wanted = switch tile.kind {
            case .icon: 1
            case .group: 2
        }
        guard clickCount == wanted, let token: RunSessionGuard = .isServerEnabled else { return }
        Task.startUnstructured { @MainActor in
            _ = try? await runLightSession(.globalObserver("collapsedTile"), token) {
                CollapseController.shared.zoom(to: tile, in: workspace)
            }
        }
    }

    /// The camera onto the tile's window or container, focus inside it (or the camera would widen back to the focused
    /// window). False: the tile is stale
    @discardableResult
    func zoom(to tile: CollapsedTile, in workspace: Workspace) -> Bool {
        let expectedWindowIds = Set(tile.windowIds)
        let node: TreeNode? = switch tile.target {
            case .window(let id):
                Window.get(byId: id)
            case .container(let key):
                workspace.rootTilingContainer.allNodesRecursive.first { candidate in
                    ObjectIdentifier(candidate) == key &&
                        !expectedWindowIds.isEmpty &&
                        candidate.allLeafWindowsRecursive.contains { expectedWindowIds.contains($0.windowId) }
                }
        }
        guard let node, node.nodeWorkspace === workspace, node.parentsWithSelf.contains(where: { $0 === workspace.rootTilingContainer }) else {
            return false
        }
        let moved = workspace.changeCameraWithHistory {
            workspace.setCamera(node)
            return true
        }
        if let window = (node as? Window) ?? node.mostRecentWindowRecursive { _ = window.focusWindow() }
        return moved
    }
}

extension TreeNode {
    @MainActor fileprivate var allNodesRecursive: [TreeNode] {
        [self] + children.flatMap(\.allNodesRecursive)
    }
}

/// One pool of `CollapsedPanel`s per display
@MainActor
final class CollapsedPanelPresenter: CollapsePresenter {
    private static let maxCachedPanelsPerDisplay = 8
    private var panels: [Int: [CollapsedPanel]] = [:]

    func show(_ displays: [CollapsedDisplay]) {
        let shown = Set(displays.map(\.monitorId))
        for monitorId in Array(panels.keys) where !shown.contains(monitorId) {
            panels[monitorId]?.forEach { $0.orderOut(nil) }
            panels.removeValue(forKey: monitorId)
        }
        for display in displays {
            var pool = panels[display.monitorId] ?? []
            while pool.count < display.tiles.count { pool.append(CollapsedPanel()) }
            for (panel, tile) in zip(pool, display.tiles) { panel.show(tile, in: display.workspace) }
            pool.dropFirst(display.tiles.count).forEach { $0.orderOut(nil) }
            let keep = max(display.tiles.count, Self.maxCachedPanelsPerDisplay)
            if pool.count > keep { pool.removeLast(pool.count - keep) }
            panels[display.monitorId] = pool
        }
    }

    func hideAll() {
        panels.values.joined().forEach { $0.orderOut(nil) }
    }
}
