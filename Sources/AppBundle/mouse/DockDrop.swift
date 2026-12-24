import AppKit
import Common

/// Applies a `DropIntent` to the tree (plan §3.1), then asks for one normal layout. The tree is left unnormalized:
/// the refresh session normalizes before it lays out, like after any command
@MainActor
final class DockDropSink: DockSink {
    private let relayout: @MainActor () -> Void
    private let mouseDown: @MainActor () -> MouseDown?

    init(
        relayout: @escaping @MainActor () -> Void = {
            scheduleCancellableCompleteRefreshSession(.resetManipulatedWithMouse, optimisticallyPreLayoutWorkspaces: true)
        },
        mouseDown: @escaping @MainActor () -> MouseDown? = { MouseDownTracker.shared.last },
    ) {
        self.relayout = relayout
        self.mouseDown = mouseDown
    }

    func dragUpdated(_: DragUpdate) {}

    func dragEnded(_ intent: DropIntent) {
        dockLog.notice("drop \(String(describing: intent.zone), privacy: .public) of \(intent.draggedWindowId)")
        if let window = Window.get(byId: intent.draggedWindowId) {
            applyDrop(
                intent.zone.forDragged(isFloat: window.isFloatingSubject),
                window: window,
                workspace: intent.point.monitorApproximation.activeWorkspace,
                floatFrame: dropFrame(of: window.windowId, at: intent.point, down: mouseDown()),
            )
        }
        relayout()
    }
}

/// `DropPlanner` is this function's pure twin: change both together. A window in a tab group moves its whole group
/// (`Window.dragSubject`); `floatFrame` is the window's own frame, and the group's strip goes on top of it
@MainActor
func applyDrop(_ zone: DropZone, window: Window, workspace: Workspace, floatFrame: Rect?) {
    switch window.windowParentCases {
        case .tilingContainer, .desktop: break
        case .macosFullscreenWindowsContainer, .macosMinimizedWindowsContainer, .macosPopupWindowsContainer,
             .macosHiddenAppsWindowsContainer, .unbound: return
    }
    let subject = window.dragSubject
    switch zone {
        case .split(let target, let side):
            let node: TreeNode? = switch target {
                case .window(let id): Window.get(byId: id).map { $0.tabGroup ?? $0 }
                case .desktop: workspace.existingDesktop.flatMap { $0.isHidden ? nil : $0 }
            }
            guard let node else { return }
            dock(subject, beside: node, side: side)
        case .tab(let targetId):
            guard let target = Window.get(byId: targetId) else { return }
            group(subject, with: target)
        case .dockRoot(let side):
            dock(subject, atRootOf: workspace, side: side)
        case .float:
            guard let desktop = workspace.existingDesktop, !desktop.isHidden else { return }
            let frame = subject === window ? floatFrame : floatFrame.map(TabGeometry.groupRect(content:))
            if subject.parent === desktop {
                if let frame { subject.placeFloat(at: frame) }
            } else {
                undock(subject)
                subject.bindAsFloat(to: workspace, at: frame)
            }
        case .none:
            break // The swap is off while a sink is attached, so the tree still holds the pre-drag place
    }
}

/// Takes the node out of its slot. The siblings that stay share its weight in proportion (`DropShares.closeUpScale`)
@MainActor
private func undock(_ node: TreeNode) {
    let parent = node.parent as? TilingContainer
    let freed = parent.map { node.getWeight($0.orientation) } ?? 0
    node.unbindFromParent()
    guard let parent, parent.layout == .tiles else { return }
    let orientation = parent.orientation
    guard let scale = DropShares.closeUpScale(remaining: parent.children.map { $0.getWeight(orientation) }, freed: freed) else { return }
    for sibling in parent.children { sibling.setWeight(orientation, sibling.getWeight(orientation) * scale) }
}

/// Window edge or Desktop edge (plan §3.1). Along the parent: the node and the target each get half of the target's
/// weight, no other sibling moves. Across: the target is wrapped in a new container that inherits its weight, 50/50
@MainActor
private func dock(_ node: TreeNode, beside target: TreeNode, side: CardinalDirection) {
    guard node !== target, let parent = target.parent as? TilingContainer else { return }
    undock(node)
    let targetIndex = target.ownIndex.orDie()
    if parent.orientation == side.orientation {
        if parent.layout == .tiles {
            let half = target.getWeight(parent.orientation) / 2
            target.setWeight(parent.orientation, half)
            node.bind(to: parent, adaptiveWeight: half, index: targetIndex + side.insertionOffset)
        } else {
            node.bind(to: parent, adaptiveWeight: WEIGHT_AUTO, index: targetIndex + side.insertionOffset)
        }
        return
    }
    let prevBinding = target.unbindFromParent()
    let newParent = TilingContainer(parent: parent, adaptiveWeight: prevBinding.adaptiveWeight, side.orientation, .tiles, index: prevBinding.index)
    target.bind(to: newParent, adaptiveWeight: 1, index: 0)
    node.bind(to: newParent, adaptiveWeight: 1, index: side.isPositive ? INDEX_BIND_LAST : 0)
}

/// The tab drop (plan v0.5, film 0:13-0:18): the target joins a new `.tabs` group in its own slot (a floating target
/// lends the group its placement), or the dragged node joins the target's group. A dragged group brings all its tabs.
/// The dropped tab is active (`kit:zs`)
@MainActor
private func group(_ node: TreeNode, with target: Window) {
    if target === node || target.tabGroup === node { return }
    if target.parents.contains(where: { ($0 as? Desktop)?.isHidden == true }) { return } // Not on screen: no target
    let active = node.mostRecentWindowRecursive
    let tabs = (node as? TilingContainer)?.children ?? [node]
    undock(node)
    let group: TilingContainer
    if let existing = target.tabGroup {
        group = existing
    } else {
        let parent = target.parent.orDie()
        let placement = target.nodeFloatPlacement
        let applied = target.lastAppliedLayoutPhysicalRect
        let orientation = ((parent as? TilingContainer)?.orientation ?? .v).opposite
        let prevBinding = target.unbindFromParent()
        // On the Desktop the group goes last, like every new float, so both drop implementations keep one order
        let index = parent is Desktop ? INDEX_BIND_LAST : prevBinding.index
        group = TilingContainer(parent: parent, adaptiveWeight: prevBinding.adaptiveWeight, orientation, .tabs, index: index)
        if parent is Desktop {
            group.floatPlacement = placement
            group.lastAppliedLayoutPhysicalRect = applied
            group.lastAppliedLayoutVirtualRect = applied
        }
        target.bind(to: group, adaptiveWeight: 1, index: 0)
    }
    for tab in tabs { tab.bind(to: group, adaptiveWeight: 1, index: INDEX_BIND_LAST) }
    active?.markAsMostRecentChild()
}

/// Screen edge: beside everything the camera shows (plan §3.1). Along the camera node (or a root with at most one
/// child, which takes the drop's axis) every child, the node included, gets an equal share of the layout rect
/// (`DropShares.screenEdge`). Across, the camera node is wrapped with the node, half and half
@MainActor
private func dock(_ node: TreeNode, atRootOf workspace: Workspace, side: CardinalDirection) {
    if workspace.cameraNode.parentsWithSelf.contains(where: { $0 === node }) { workspace.setCamera(nil) }
    if let desktop = workspace.cameraNode.parents.first(where: { $0 is Desktop }) { workspace.setCamera(desktop) }
    undock(node)
    let index = side.isPositive ? INDEX_BIND_LAST : 0
    switch workspace.cameraNode.tilingTreeNodeCasesOrDie() {
        case .tilingContainer(let container) where container.takesScreenEdgeDock(along: side):
            container.changeOrientation(side.orientation)
            let orientation = container.orientation
            let children = container.children
            let size = workspace.layoutRect.size
            let weights = DropShares.screenEdge(existingCount: children.count, extent: orientation == .h ? size.width : size.height)
            for (child, weight) in zip(children, weights.existing) { child.setWeight(orientation, weight) }
            node.bind(to: container, adaptiveWeight: weights.new, index: index)
        case .tilingContainer(let container) where container.isRootContainer:
            let prevRoot = workspace.rootTilingContainer
            prevRoot.unbindFromParent()
            _ = TilingContainer(parent: workspace, adaptiveWeight: WEIGHT_AUTO, side.orientation, .tiles, index: 0)
            prevRoot.bind(to: workspace.rootTilingContainer, adaptiveWeight: WEIGHT_AUTO, index: 0)
            node.bind(to: workspace.rootTilingContainer, adaptiveWeight: WEIGHT_AUTO, index: side.insertionOffset)
        case .tilingContainer, .window, .desktop:
            let camera = workspace.cameraNode
            let parent = camera.parent.orDie("A non-root camera node is inside the root container")
            let prevBinding = camera.unbindFromParent()
            let newParent = TilingContainer(parent: parent, adaptiveWeight: prevBinding.adaptiveWeight, side.orientation, .tiles, index: prevBinding.index)
            camera.bind(to: newParent, adaptiveWeight: 1, index: 0)
            node.bind(to: newParent, adaptiveWeight: 1, index: index)
            workspace.setCamera(newParent)
    }
}

extension TilingContainer {
    /// Along its axis, or a root with at most one child, which takes the drop's axis (plan §2.1). Never a tab group:
    /// a screen-edge dock while the camera frames one docks beside the group, it doesn't add a tab
    fileprivate func takesScreenEdgeDock(along side: CardinalDirection) -> Bool {
        layout == .tiles && (orientation == side.orientation || (isRootContainer && children.count <= 1))
    }
}

extension Workspace {
    /// `Desktop.placementRect` for a planned camera tree: the Desktop's float area there, else the visible rect
    @MainActor func floatArea(of camera: FrozenTreeNode) -> Rect {
        guard let key = camera.desktopKey, let area = geometry(of: camera).floatAreas[key] else { return workspaceMonitor.visibleRect }
        return area
    }
}

extension FrozenTreeNode {
    fileprivate var desktopKey: ObjectIdentifier? {
        switch self {
            case .desktop(let d): d.key
            case .window: nil
            case .container(let c): c.children.lazy.compactMap(\.desktopKey).first
        }
    }
}
