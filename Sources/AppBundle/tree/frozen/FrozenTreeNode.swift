import AppKit
import Common

/// A value snapshot of a tiling tree. It serves `TreeGeometry`, the closed-windows cache and (plan §3.2, §7) the drop
/// planner and persistence. `key`s identify the live nodes a snapshot was taken from and take no part in equality,
/// so a snapshot built by hand equals one frozen from a live tree of the same shape
enum FrozenTreeNode: Equatable, Sendable {
    case container(FrozenContainer)
    case window(FrozenWindow)
    case desktop(FrozenDesktop)

    @MainActor init(_ node: TreeNode) {
        switch node.tilingTreeNodeCasesOrDie() {
            case .window(let w): self = .window(FrozenWindow(w))
            case .tilingContainer(let c): self = .container(FrozenContainer(c))
            case .desktop(let d): self = .desktop(FrozenDesktop(d))
        }
    }

    var weight: CGFloat {
        switch self {
            case .container(let c): c.weight
            case .window(let w): w.weight
            case .desktop(let d): d.weight
        }
    }

    /// The container's layout kind, nil for a window or the Desktop. A `.tabs` group shows one window in its rect
    /// (`TabGeometry`), so rules that look at window sizes treat the group as one window
    // periphery:ignore - the v0.5 collapse rule (lane L10) reads it
    var layout: Layout? {
        if case .container(let c) = self { return c.layout }
        return nil
    }
}

struct FrozenContainer: Equatable, Sendable {
    let key: ObjectIdentifier?
    let children: [FrozenTreeNode]
    let layout: Layout
    let orientation: Orientation
    let weight: CGFloat
    /// A tab group shows this child (the active tab)
    let mostRecentChildIndex: Int?
    /// Floating groups only: `TilingContainer.floatPlacement`
    let placement: FloatPlacement?

    init(
        key: ObjectIdentifier? = nil,
        children: [FrozenTreeNode],
        layout: Layout,
        orientation: Orientation,
        weight: CGFloat,
        mostRecentChildIndex: Int? = nil,
        placement: FloatPlacement? = nil,
    ) {
        self.key = key
        self.children = children
        self.layout = layout
        self.orientation = orientation
        self.weight = weight
        self.mostRecentChildIndex = mostRecentChildIndex
        self.placement = placement
    }

    @MainActor init(_ container: TilingContainer) {
        key = ObjectIdentifier(container)
        children = container.children.map(FrozenTreeNode.init)
        layout = container.layout
        orientation = container.orientation
        weight = getWeightOrNil(container) ?? 1
        mostRecentChildIndex = container.mostRecentChild?.ownIndex
        placement = container.isFloatingGroup ? container.floatPlacement : nil
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.children == rhs.children && lhs.layout == rhs.layout && lhs.orientation == rhs.orientation &&
            lhs.weight == rhs.weight && lhs.mostRecentChildIndex == rhs.mostRecentChildIndex && lhs.placement == rhs.placement
    }
}

struct FrozenWindow: Equatable, Sendable {
    let id: UInt32
    let weight: CGFloat
    /// Floats only
    let placement: FloatPlacement?
    /// Floats only: `Window.floatReadBackSize`
    let readBackSize: CGSize?

    init(id: UInt32, weight: CGFloat, placement: FloatPlacement? = nil, readBackSize: CGSize? = nil) {
        self.id = id
        self.weight = weight
        self.placement = placement
        self.readBackSize = readBackSize
    }

    @MainActor init(_ window: Window) {
        id = window.windowId
        weight = getWeightOrNil(window) ?? 1
        let isFloat = window.parent is Desktop
        placement = isFloat ? window.floatPlacement : nil
        readBackSize = isFloat ? window.floatReadBackSize : nil
    }
}

struct FrozenDesktop: Equatable, Sendable {
    let key: ObjectIdentifier?
    let weight: CGFloat
    let floats: [FrozenWindow]
    /// Floating tab groups, each with its placement
    let groups: [FrozenContainer]

    init(key: ObjectIdentifier? = nil, weight: CGFloat, floats: [FrozenWindow], groups: [FrozenContainer] = []) {
        self.key = key
        self.weight = weight
        self.floats = floats
        self.groups = groups
    }

    @MainActor init(_ desktop: Desktop) {
        key = ObjectIdentifier(desktop)
        weight = getWeightOrNil(desktop) ?? 1
        floats = desktop.floats.map(FrozenWindow.init)
        groups = desktop.floatGroups.map(FrozenContainer.init)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.weight == rhs.weight && lhs.floats == rhs.floats && lhs.groups == rhs.groups
    }

    var windowIds: [UInt32] { floats.map(\.id) + groups.flatMap { $0.children.flatMap(\.windowIds) } }
}

extension FrozenTreeNode {
    var windowIds: [UInt32] {
        switch self {
            case .window(let w): [w.id]
            case .container(let c): c.children.flatMap(\.windowIds)
            case .desktop(let d): d.windowIds
        }
    }
}

@MainActor private func getWeightOrNil(_ node: TreeNode) -> CGFloat? {
    ((node.parent as? TilingContainer)?.orientation).map { node.getWeight($0) }
}
