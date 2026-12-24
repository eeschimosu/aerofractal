import AppKit

extension Workspace {
    @MainActor
    func layoutWorkspace(geometry: TreeGeometry? = nil, parkedWindowIds: Set<UInt32>? = nil) async throws {
        if isEffectivelyEmpty { return }
        try await layoutRecursive(LayoutContext(self, geometry: geometry, parkedWindowIds: parkedWindowIds))
    }
}

extension TreeNode {
    @MainActor
    fileprivate func layoutRecursive(_ context: LayoutContext) async throws {
        switch nodeCases {
            case .workspace(let workspace):
                guard let frame = context.geometry.frame(of: self) else { return }
                lastAppliedLayoutPhysicalRect = frame.physical
                lastAppliedLayoutVirtualRect = frame.virtual
                try await workspace.cameraNode.layoutRecursive(context)
            case .desktop(let desktop):
                guard let frame = context.geometry.frame(of: self) else { return }
                lastAppliedLayoutPhysicalRect = frame.physical
                lastAppliedLayoutVirtualRect = frame.virtual
                let area = context.geometry.floatArea(of: desktop) ?? frame.physical
                for window in desktop.floats where !context.parked.contains(window.windowId) {
                    try await window.layoutFloat(area, context)
                }
                // A group's parked tabs stop at the parked-window case below
                for group in desktop.floatGroups {
                    try await group.layoutRecursive(context)
                }
            case .window(let window) where context.parked.contains(window.windowId):
                return // Wholly off screen under a rect camera: parked instead
            case .window(let window) where window.parent is Desktop:
                // The camera is on the float: it gets the whole frame, and its placement is untouched
                guard let frame = context.geometry.frame(of: self) else { return }
                if window.windowId != currentlyManipulatedWithMouseWindowId { window.applyFloatFrame(frame.physical) }
            case .window(let window):
                guard let frame = context.geometry.frame(of: self) else { return }
                if window.windowId != currentlyManipulatedWithMouseWindowId {
                    lastAppliedLayoutVirtualRect = frame.virtual
                    lastAppliedLayoutPhysicalRect = frame.physical
                    // Parked under its tile: a frame now would pull it out of the corner on every refresh
                    if context.collapsed.contains(window.windowId) { return }
                    window.setAxFrame(frame.physical.topLeftCorner, frame.physical.size)
                }
            case .tilingContainer(let container):
                guard let frame = context.geometry.frame(of: self) else { return }
                lastAppliedLayoutPhysicalRect = frame.physical
                lastAppliedLayoutVirtualRect = frame.virtual
                // A tab group lays out its active tab only; the others park (`Workspace.windowsToPark`)
                let laidOut = container.layout == .tabs ? container.mostRecentChild.map { [$0] } ?? [] : container.children
                for child in laidOut {
                    if let weight = context.geometry.weight(of: child) {
                        child.setWeight(container.orientation, weight)
                    }
                    try await child.layoutRecursive(context)
                }
            case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer,
                 .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
                return // Nothing to do for weirdos
        }
    }
}

private let floatApplyTolerance: CGFloat = 2

private struct LayoutContext {
    let geometry: TreeGeometry
    let collapsed: Set<UInt32>
    /// Under a rect camera the whole root is laid out; these windows are parked rather than moved off screen
    let parked: Set<UInt32>

    @MainActor
    init(_ workspace: Workspace, geometry: TreeGeometry? = nil, parkedWindowIds: Set<UInt32>? = nil) {
        let resolvedGeometry = geometry ?? workspace.layoutGeometry
        self.geometry = resolvedGeometry
        self.collapsed = Set(workspace.collapsedTiles(using: resolvedGeometry).flatMap(\.windowIds))
        self.parked = workspace.cameraRect == nil
            ? []
            : (parkedWindowIds ?? workspace.windowsToPark(using: resolvedGeometry).map(\.windowId).toSet())
    }
}

extension Window {
    /// Plan §2.2: the rect comes from the placement. A float without one adopts its current frame, so it stays put
    @MainActor
    fileprivate func layoutFloat(_ desktopRect: Rect, _ context: LayoutContext) async throws {
        if windowId == currentlyManipulatedWithMouseWindowId { return }
        if floatPlacement == nil {
            guard let rect = try await getAxRect(.cancellable) else { return }
            let placement = FloatPlacement(rect, in: desktopRect)
            floatPlacement = placement
            lastAppliedLayoutPhysicalRect = rect
            lastAppliedLayoutVirtualRect = rect
            applyFloatFrame(placement.rect(in: desktopRect)) // Moves only a window the clamp pulled inside
            return
        }
        guard let rect = context.geometry.frame(of: self)?.physical else { return }
        applyFloatFrame(rect)
    }

    /// Floats the layout didn't move are never touched, so they don't fight the user
    @MainActor
    fileprivate func applyFloatFrame(_ rect: Rect) {
        let moved = lastAppliedLayoutPhysicalRect.map { !$0.isClose(to: rect, tolerance: floatApplyTolerance) } ?? true
        lastAppliedLayoutPhysicalRect = rect
        lastAppliedLayoutVirtualRect = rect
        if moved { setAxFrame(rect.topLeftCorner, rect.size) }
    }
}
