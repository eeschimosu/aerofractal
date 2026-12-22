import AppKit
import Common

final class TilingContainer: TreeNode, NonLeafTreeNodeObject { // todo consider renaming to GenericContainer
    fileprivate var _orientation: Orientation
    var orientation: Orientation { _orientation }
    var layout: Layout
    /// Floating groups only (a `.tabs` container on the Desktop): the group's rect, strip included, as fractions of the
    /// Desktop. Written like a float's (`placeFloat(at:)`), never by layout
    var floatPlacement: FloatPlacement? = nil

    @MainActor
    init(parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, _ orientation: Orientation, _ layout: Layout, index: Int) {
        self._orientation = orientation
        self.layout = layout
        super.init(parent: parent, adaptiveWeight: adaptiveWeight, index: index)
    }

    @MainActor
    static func newHTiles(parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) -> TilingContainer {
        TilingContainer(parent: parent, adaptiveWeight: adaptiveWeight, .h, .tiles, index: index)
    }

    @MainActor
    static func newVTiles(parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) -> TilingContainer {
        TilingContainer(parent: parent, adaptiveWeight: adaptiveWeight, .v, .tiles, index: index)
    }
}

extension TilingContainer {
    var isRootContainer: Bool { parent is Workspace }

    /// A tab group that floats on the Desktop as one unit (spec `kit:Hs`, `Is`)
    var isFloatingGroup: Bool { parent is Desktop }

    @MainActor
    func changeOrientation(_ targetOrientation: Orientation) {
        if orientation == targetOrientation {
            return
        }
        if config.enableNormalizationOppositeOrientationForNestedContainers {
            var orientation = targetOrientation
            parentsWithSelf
                .filterIsInstance(of: TilingContainer.self)
                .forEach {
                    $0._orientation = orientation
                    orientation = orientation.opposite
                }
        } else {
            _orientation = targetOrientation
        }
    }

    func normalizeOppositeOrientationForNestedContainers() {
        if orientation == (parent as? TilingContainer)?.orientation {
            _orientation = orientation.opposite
        }
        for child in children {
            (child as? TilingContainer)?.normalizeOppositeOrientationForNestedContainers()
        }
    }
}

enum Layout: String {
    case tiles
    /// A tab group: the most recent child fills the rect below a strip, the other children park behind it (plan v0.5)
    case tabs
}

/// The strip of a tab group: 34 pt at the top of the group's rect (spec §Tab groups, `kit:O`). The window's own frame
/// is the rect below it
enum TabGeometry {
    static let stripHeight: CGFloat = 34

    static func stripRect(group: Rect) -> Rect {
        Rect(topLeftX: group.topLeftX, topLeftY: group.topLeftY, width: group.width, height: min(stripHeight, group.height))
    }

    static func contentRect(group: Rect) -> Rect {
        let strip = min(stripHeight, group.height)
        return Rect(topLeftX: group.topLeftX, topLeftY: group.topLeftY + strip, width: group.width, height: group.height - strip)
    }

    /// The group around a window frame: the strip goes on top of it
    static func groupRect(content: Rect) -> Rect {
        Rect(topLeftX: content.topLeftX, topLeftY: content.topLeftY - stripHeight, width: content.width, height: content.height + stripHeight)
    }
}

extension TreeNode {
    /// The tab group this node is a tab of
    var tabGroup: TilingContainer? {
        guard let parent = parent as? TilingContainer, parent.layout == .tabs else { return nil }
        return parent
    }

    /// Windows behind the active tab of every tab group in this subtree: they park (plan v0.5)
    var parkedTabWindowsRecursive: [Window] {
        switch self {
            case let group as TilingContainer where group.layout == .tabs:
                let active = group.mostRecentChild
                return group.children.flatMap { $0 === active ? $0.parkedTabWindowsRecursive : $0.allLeafWindowsRecursive }
            case is Window: return []
            default: return children.flatMap(\.parkedTabWindowsRecursive)
        }
    }
}

extension Window {
    /// What a drag of this window moves: its whole tab group, which floats and docks as a unit (spec `kit:Bs`), else
    /// the window. A single tab leaves its group only through the strip (tear-off)
    var dragSubject: TreeNode { tabGroup ?? self }

    /// The drag subject floats on the Desktop
    var isFloatingSubject: Bool { dragSubject.parent is Desktop }
}
