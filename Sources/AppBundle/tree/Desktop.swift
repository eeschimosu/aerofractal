import AppKit
import Common

/// The region where windows float (plan §2.1). Shown, it is a child of a `TilingContainer` with a weight and a rect
/// like any docked tile. Hidden, it is a direct child of the `Workspace`, and its floats park
final class Desktop: TreeNode, NonLeafTreeNodeObject {
    /// Windows that float alone
    var floats: [Window] { children.filterIsInstance(of: Window.self) }
    /// Tab groups that float as one unit, each with its own placement (spec `kit:Hs`, `Is`)
    var floatGroups: [TilingContainer] { children.filterIsInstance(of: TilingContainer.self) }
    /// Floats and the tabs of floating groups
    var floatWindowsRecursive: [Window] { children.flatMap(\.allLeafWindowsRecursive) }

    var isHidden: Bool { parent is Workspace }

    /// The rect placements are fractions of: the Desktop's float area, or the visible rect while the Desktop is off
    /// camera or hidden
    @MainActor var placementRect: Rect? {
        guard let workspace = nodeWorkspace else { return nil }
        return workspace.layoutGeometry.floatArea(of: self) ?? workspace.workspaceMonitor.visibleRect
    }

    /// A floating group without tabs goes; one with a single tab is replaced by it, which keeps the group's placement
    /// (plan v0.5). `DropPlanner` mirrors this pass
    @MainActor func normalizeFloatGroups() {
        for group in floatGroups {
            if group.children.isEmpty {
                group.unbindFromParent()
            } else if let tab = group.children.singleOrNil() as? Window {
                let placement = group.floatPlacement
                let workspace = nodeWorkspace
                let wasCamera = workspace?.cameraRoot === group
                tab.unbindFromParent()
                group.unbindFromParent()
                tab.bind(to: self, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
                tab.floatPlacement = placement
                tab.floatReadBackSize = nil
                tab.lastAppliedLayoutPhysicalRect = nil
                tab.lastAppliedLayoutVirtualRect = nil
                if wasCamera { workspace?.setCamera(tab) }
            }
        }
    }
}

/// A float's rect as fractions of its Desktop's rect, origin and size alike (plan §2.2)
struct FloatPlacement: Equatable, Sendable {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat

    init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// Clamped into [0, 1]: a window that hangs off the Desktop or is larger than it is pulled inside (plan §2.2).
    /// After that a float never leaves the Desktop
    init(_ rect: Rect, in desktop: Rect) {
        let w = desktop.width > 0 ? desktop.width : 1
        let h = desktop.height > 0 ? desktop.height : 1
        let fw = min(max(rect.width / w, 0), 1)
        let fh = min(max(rect.height / h, 0), 1)
        self.init(
            x: min(max((rect.topLeftX - desktop.topLeftX) / w, 0), 1 - fw),
            y: min(max((rect.topLeftY - desktop.topLeftY) / h, 0), 1 - fh),
            width: fw,
            height: fh,
        )
    }

    func rect(in desktop: Rect) -> Rect {
        Rect(
            topLeftX: desktop.topLeftX + x * desktop.width,
            topLeftY: desktop.topLeftY + y * desktop.height,
            width: width * desktop.width,
            height: height * desktop.height,
        )
    }

    /// At least `readBackSize` when the app refused the placement's size, pushed inside the Desktop. The fractions
    /// win again once they are the larger size, so the float grows back with the Desktop
    func rect(in desktop: Rect, readBackSize: CGSize?) -> Rect {
        let rect = rect(in: desktop)
        guard let readBackSize else { return rect }
        let size = CGSize(width: max(rect.width, readBackSize.width), height: max(rect.height, readBackSize.height))
        return Rect(
            topLeftX: max(min(rect.topLeftX, desktop.maxX - size.width), desktop.minX),
            topLeftY: max(min(rect.topLeftY, desktop.maxY - size.height), desktop.minY),
            width: size.width,
            height: size.height,
        )
    }
}

extension TreeNode {
    /// Leaves that are not under a Desktop
    var dockedWindowsRecursive: [Window] {
        switch self {
            case let window as Window: window.parent is Desktop ? [] : [window]
            case is Desktop: []
            default: children.flatMap(\.dockedWindowsRecursive)
        }
    }

    var mostRecentDockedWindowRecursive: Window? {
        switch self {
            case let window as Window: return window.parent is Desktop ? nil : window
            case is Desktop: return nil
            default:
                for child in mruChildren {
                    if let window = child.mostRecentDockedWindowRecursive { return window }
                }
                return nil
        }
    }

    var desktopRecursive: Desktop? {
        if let desktop = self as? Desktop { return desktop }
        for child in children {
            if let desktop = child.desktopRecursive { return desktop }
        }
        return nil
    }
}
