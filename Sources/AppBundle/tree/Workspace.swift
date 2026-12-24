import AppKit
import Common

@MainActor private var workspaceNameToWorkspace: [String: Workspace] = [:]

@MainActor private var screenPointToPrevVisibleWorkspace: [CGPoint: String] = [:]
@MainActor private var screenPointToVisibleWorkspace: [CGPoint: Workspace] = [:]
@MainActor private var visibleWorkspaceToScreenPoint: [Workspace: CGPoint] = [:]
/// The visible rect of each screen a workspace was shown on, so a display that goes away can be mapped (plan §7)
@MainActor private var screenPointToVisibleRect: [CGPoint: Rect] = [:]

// The returned workspace must be invisible and it must belong to the monitor at the point
@MainActor
private func getStubWorkspace(forPoint point: CGPoint) -> Workspace {
    if let prev = screenPointToPrevVisibleWorkspace[point].map({ Workspace.get(byName: $0) }),
       !prev.isVisible && prev.workspaceMonitor.rect.topLeftCorner == point
    {
        return prev
    }
    if let candidate = Workspace.all
        .first(where: { !$0.isVisible && $0.workspaceMonitor.rect.topLeftCorner == point })
    {
        return candidate
    }
    return (1 ... Int.max).lazy
        .map { Workspace.get(byName: String($0)) }
        .first { $0.isEffectivelyEmpty && !$0.isVisible }
        .orDie("Can't create empty workspace")
}

final class Workspace: TreeNode, NonLeafTreeNodeObject, Hashable, Comparable {
    let name: String
    nonisolated private let nameLogicalSegments: StringLogicalSegments
    /// `assignedMonitorPoint` must be interpreted only when the workspace is invisible
    fileprivate var assignedMonitorPoint: CGPoint? = nil
    weak var selection: TreeNode? = nil
    /// `nil` means the whole workspace. Otherwise a node inside `rootTilingContainer`. A node camera ends a rect camera
    weak var cameraRoot: TreeNode? = nil {
        didSet { if cameraRoot != nil { cameraRect = nil } }
    }
    /// The rect camera (`layout/RectCamera.swift`): fractions of the root layout. Only while `cameraRoot` is nil
    var cameraRect: CGRect? = nil
    var cameraHistory = CameraHistory()

    @MainActor
    private init(_ name: String) {
        self.name = name
        self.nameLogicalSegments = name.toLogicalSegments()
        super.init(parent: NilTreeNode.instance, adaptiveWeight: 0, index: 0)
    }

    @MainActor static var all: [Workspace] {
        workspaceNameToWorkspace.values.sorted()
    }

    @MainActor static func get(byName name: String) -> Workspace {
        if let existing = workspaceNameToWorkspace[name] {
            return existing
        } else {
            let workspace = Workspace(name)
            workspaceNameToWorkspace[name] = workspace
            return workspace
        }
    }

    nonisolated static func < (lhs: Workspace, rhs: Workspace) -> Bool {
        lhs.nameLogicalSegments < rhs.nameLogicalSegments
    }

    override func getWeight(_ targetOrientation: Orientation) -> CGFloat {
        workspaceMonitor.visibleRectPaddedByOuterGaps.getDimension(targetOrientation)
    }

    override func setWeight(_ targetOrientation: Orientation, _ newValue: CGFloat) {
        die("It's not possible to change weight of Workspace")
    }

    @MainActor
    var description: String {
        let description = [
            ("name", name),
            ("isVisible", String(isVisible)),
            ("isEffectivelyEmpty", String(isEffectivelyEmpty)),
        ].map { "\($0.0): \(String(describing: $0.1).singleQuoted)" }.joined(separator: ", ")
        return "Workspace(\(description))"
    }

    @MainActor
    static func garbageCollectUnusedWorkspaces() {
        workspaceNameToWorkspace = workspaceNameToWorkspace.filter { (_, workspace: Workspace) in
            !workspace.isEffectivelyEmpty ||
                workspace.isVisible ||
                workspace.name == focus.workspace.name
        }
    }

    nonisolated static func == (lhs: Workspace, rhs: Workspace) -> Bool {
        check((lhs === rhs) == (lhs.name == rhs.name), "lhs: \(lhs) rhs: \(rhs)")
        return lhs === rhs
    }

    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

extension Workspace {
    @MainActor
    var isVisible: Bool { visibleWorkspaceToScreenPoint.keys.contains(self) }
    @MainActor
    var workspaceMonitor: Monitor {
        visibleWorkspaceToScreenPoint[self]?.monitorApproximation
            ?? assignedMonitorPoint?.monitorApproximation
            ?? mainMonitor
    }
}

extension Monitor {
    @MainActor
    var activeWorkspace: Workspace {
        if let existing = screenPointToVisibleWorkspace[rect.topLeftCorner] {
            return existing
        }
        // What if monitor configuration changed? (frame.origin is changed)
        rearrangeWorkspacesOnMonitors()
        if let existing = screenPointToVisibleWorkspace[rect.topLeftCorner] {
            return existing
        }
        let nearest = rect.topLeftCorner.monitorApproximation.rect.topLeftCorner
        return screenPointToVisibleWorkspace[nearest]
            ?? screenPointToVisibleWorkspace.values.first
            ?? Workspace.get(byName: "1")
    }

    @MainActor
    func setActiveWorkspace(_ workspace: Workspace) -> Bool {
        screenPointToVisibleRect[rect.topLeftCorner] = visibleRect
        return rect.topLeftCorner.setActiveWorkspace(workspace)
    }
}

@MainActor
func gcMonitors(_ monitors: [any Monitor] = monitors) {
    if screenPointToVisibleWorkspace.count != monitors.count {
        rearrangeWorkspacesOnMonitors(monitors)
    }
}

extension CGPoint {
    @MainActor
    fileprivate func setActiveWorkspace(_ workspace: Workspace) -> Bool {
        if let prevMonitorPoint = visibleWorkspaceToScreenPoint[workspace] {
            visibleWorkspaceToScreenPoint.removeValue(forKey: workspace)
            screenPointToPrevVisibleWorkspace[prevMonitorPoint] =
                screenPointToVisibleWorkspace.removeValue(forKey: prevMonitorPoint)?.name
        }
        if let prevWorkspace = screenPointToVisibleWorkspace[self] {
            screenPointToPrevVisibleWorkspace[self] =
                screenPointToVisibleWorkspace.removeValue(forKey: self)?.name
            visibleWorkspaceToScreenPoint.removeValue(forKey: prevWorkspace)
        }
        visibleWorkspaceToScreenPoint[workspace] = self
        screenPointToVisibleWorkspace[self] = workspace
        workspace.assignedMonitorPoint = self
        return true
    }
}

/// A workspace whose display went away would be invisible with no way back, now that workspace commands are gone.
/// Its windows float on the Desktop of the display nearest to it instead (plan §7)
@MainActor
private func rearrangeWorkspacesOnMonitors(_ monitors: [any Monitor] = monitors) {
    let newScreens = monitors.map(\.rect.topLeftCorner)
    var newScreenToOldScreenMapping: [CGPoint: CGPoint] = [:]
    for (oldScreen, _) in screenPointToVisibleWorkspace {
        guard let newScreen = newScreens.minBy({ ($0 - oldScreen).vectorLength }) else { continue }
        if let prevOldScreen = newScreenToOldScreenMapping[newScreen] {
            if (prevOldScreen - newScreen).vectorLength <= (oldScreen - newScreen).vectorLength {
                // newScreen has already been assigned to a closer oldScreen.
                continue
            }
        }
        newScreenToOldScreenMapping[newScreen] = oldScreen
    }

    let oldScreenPointToVisibleWorkspace = screenPointToVisibleWorkspace
    let oldScreenPointToVisibleRect = screenPointToVisibleRect
    screenPointToVisibleWorkspace = [:]
    visibleWorkspaceToScreenPoint = [:]
    screenPointToVisibleRect = Dictionary(monitors.map { ($0.rect.topLeftCorner, $0.visibleRect) }, uniquingKeysWith: { first, _ in first })

    for newScreen in newScreens {
        if let existingVisibleWorkspace = newScreenToOldScreenMapping[newScreen].flatMap({ oldScreenPointToVisibleWorkspace[$0] }),
           newScreen.setActiveWorkspace(existingVisibleWorkspace)
        {
            continue
        }
        let stubWorkspace = getStubWorkspace(forPoint: newScreen)
        check(newScreen.setActiveWorkspace(stubWorkspace),
              "getStubWorkspace generated incompatible stub workspace (\(stubWorkspace)) for the monitor (\(newScreen)")
    }

    for (oldScreen, orphan) in oldScreenPointToVisibleWorkspace where !orphan.isVisible {
        guard let newScreen = newScreens.minBy({ ($0 - oldScreen).vectorLength }),
              let survivor = screenPointToVisibleWorkspace[newScreen],
              let oldRect = oldScreenPointToVisibleRect[oldScreen]
        else { continue }
        mergeOrphanWindows(of: orphan, shownIn: oldRect, into: survivor)
    }
}

/// Every window of `orphan` floats on `survivor`'s Desktop. Its rect on the lost display, as fractions of that display's
/// visible rect, becomes its placement on the Desktop. Windows in a macOS state follow to the same container
@MainActor
private func mergeOrphanWindows(of orphan: Workspace, shownIn oldRect: Rect, into survivor: Workspace) {
    let geometry = TreeGeometry(
        FrozenTreeNode(orphan.rootTilingContainer),
        oldRect.topLeftCorner,
        width: oldRect.width,
        height: oldRect.height,
        virtual: oldRect,
        visible: oldRect,
        innerGaps: ResolvedGaps(gaps: config.gaps, monitor: orphan.workspaceMonitor).inner,
    )
    let hiddenFloats = orphan.existingDesktop.flatMap { $0.isHidden ? $0.floatWindowsRecursive : nil } ?? []
    let shownWindows = orphan.rootTilingContainer.allLeafWindowsRecursive
    survivor.showDesktop() // A hidden Desktop would park them
    let desktop = survivor.desktop
    for window in shownWindows + hiddenFloats {
        let placement = geometry.windowFrames[window.windowId].map { FloatPlacement($0, in: oldRect) } ?? window.floatPlacement
        window.bind(to: desktop, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
        window.floatPlacement = placement
        window.floatReadBackSize = nil
        window.lastAppliedLayoutPhysicalRect = nil
        window.lastAppliedLayoutVirtualRect = nil
    }
    for window in orphan.macOsNativeFullscreenWindowsContainer.children {
        window.bind(to: survivor.macOsNativeFullscreenWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
    }
    for window in orphan.macOsNativeHiddenAppsWindowsContainer.children {
        window.bind(to: survivor.macOsNativeHiddenAppsWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
    }
    orphan.setCamera(nil)
}
