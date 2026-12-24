import AppKit
import Common

/// Plan §3.1-3.2: the tree a drop leads to, computed on a value snapshot so the stage can show the after-layout while
/// the pointer hovers. It mirrors `applyDrop` (`mouse/DockDrop.swift`) step by step, followed by one normalization
/// pass like the refresh session runs; `DropPlannerTest.testPlannerMatchesApplyDropForEveryZone` holds the two
/// together, `TabDropPlannerTest` for tab drops and groups. The one thing it does not know is the MRU order below the
/// top child, so a container that loses its most recent child reports its last child as the most recent one
enum DropPlanner {
    struct Normalization: Equatable {
        var flatten: Bool
        var oppositeOrientation: Bool

        @MainActor static var current: Self {
            Self(flatten: config.enableNormalizationFlattenContainers, oppositeOrientation: config.enableNormalizationOppositeOrientationForNestedContainers)
        }
    }

    /// A node of the snapshot: containers and the Desktop by their live key, windows by id
    enum NodeRef: Equatable {
        case key(ObjectIdentifier)
        case window(UInt32)

        @MainActor init(_ node: TreeNode) {
            self = (node as? Window).map { .window($0.windowId) } ?? .key(ObjectIdentifier(node))
        }
    }

    struct Plan: Equatable {
        let root: FrozenTreeNode
        /// The camera node after the drop: what the display shows
        let camera: FrozenTreeNode
    }

    /// `root`: the display's root container. `camera`: the camera node, nil for the root. `layoutSize`: the rect the
    /// camera node fills (`Workspace.layoutRect`). `floatFrame`: where the dragged window stands, for a float drop.
    /// `floatArea`: the rect a camera tree's Desktop placements are fractions of (`Desktop.placementRect`)
    static func plan(
        _ root: FrozenTreeNode,
        camera: NodeRef?,
        layoutSize: CGSize,
        dragged: UInt32,
        zone: DropZone,
        floatFrame: Rect?,
        normalization: Normalization,
        floatArea: (FrozenTreeNode) -> Rect,
    ) -> Plan {
        let tree = PlanTree(root, camera: camera)
        tree.apply(zone, dragged: dragged, layoutSize: layoutSize, floatFrame: floatFrame, floatArea: floatArea)
        tree.normalize(normalization)
        return Plan(root: tree.root.frozen, camera: tree.cameraNode.frozen)
    }
}

/// The shares both drop implementations use, so they agree to the last bit
enum DropShares {
    /// Weights for a screen-edge dock into a `.tiles` camera node of `extent` along the drop's axis: every child, the
    /// new window included, gets an equal share (1/2, then thirds, then quarters; film 0:22-0:25). Written in absolute
    /// units, so the layout gives exactly these shares even when the node just took the drop's axis
    static func screenEdge(existingCount: Int, extent: CGFloat) -> (existing: [CGFloat], new: CGFloat) {
        let share = extent / CGFloat(existingCount + 1)
        return (Array(repeating: share, count: existingCount), share)
    }

    static func sum(_ weights: [CGFloat]) -> CGFloat { weights.reduce(0, +) }

    /// Undock: the siblings that stay share the freed weight in proportion, so the weights keep adding up to the
    /// container's extent and the shares of a later dock come out exact
    static func closeUpScale(remaining: [CGFloat], freed: CGFloat) -> CGFloat? {
        let sum = sum(remaining)
        return sum > 0 ? (sum + freed) / sum : nil
    }
}

/// A mutable copy of a `FrozenTreeNode`, so the drop ops read like their live twins in `mouse/DockDrop.swift`
private final class PlanNode {
    enum Kind {
        case container(Layout, Orientation)
        case window(UInt32)
        case desktop
    }

    var kind: Kind
    let key: ObjectIdentifier?
    /// The live `adaptiveWeight` while the parent is a container
    var weight: CGFloat
    /// Floats and floating groups
    var placement: FloatPlacement?
    var readBackSize: CGSize?
    private(set) var children: [PlanNode] = []
    private(set) weak var parent: PlanNode?
    /// Containers: the child `mostRecentChild` returns. Nil: the last child
    var mostRecent: PlanNode?

    init(_ kind: Kind, key: ObjectIdentifier?, weight: CGFloat) {
        self.kind = kind
        self.key = key
        self.weight = weight
    }

    convenience init(_ frozen: FrozenTreeNode) {
        switch frozen {
            case .window(let w):
                self.init(.window(w.id), key: nil, weight: w.weight)
                placement = w.placement
                readBackSize = w.readBackSize
            case .desktop(let d):
                self.init(.desktop, key: d.key, weight: d.weight)
                for float in d.floats { PlanNode(.window(float)).attach(to: self, index: children.count) }
                for group in d.groups { PlanNode(.container(group)).attach(to: self, index: children.count) }
            case .container(let c):
                self.init(.container(c.layout, c.orientation), key: c.key, weight: c.weight)
                placement = c.placement
                for child in c.children { PlanNode(child).attach(to: self, index: children.count) }
                mostRecent = c.mostRecentChildIndex.flatMap { children.indices.contains($0) ? children[$0] : nil }
        }
    }

    /// `TreeNode.tabGroup`
    var tabGroup: PlanNode? { parent?.layout == .tabs ? parent : nil }

    /// `TreeNode.mostRecentWindowRecursive`
    var mostRecentWindow: PlanNode? { windowId != nil ? self : (mostRecent ?? children.last)?.mostRecentWindow }

    var windowId: UInt32? {
        if case .window(let id) = kind { return id }
        return nil
    }

    var isDesktop: Bool {
        if case .desktop = kind { return true }
        return false
    }

    var orientation: Orientation? {
        if case .container(_, let o) = kind { return o }
        return nil
    }

    var layout: Layout? {
        if case .container(let l, _) = kind { return l }
        return nil
    }

    var isContainer: Bool { orientation != nil }

    var ownIndex: Int? { parent?.children.firstIndex { $0 === self } }

    var allNodes: [PlanNode] { [self] + children.flatMap(\.allNodes) }

    func setOrientation(_ orientation: Orientation) {
        if case .container(let layout, _) = kind { kind = .container(layout, orientation) }
    }

    /// Without touching the MRU, for building the copy
    private func attach(to parent: PlanNode, index: Int) {
        parent.children.insert(self, at: index)
        self.parent = parent
    }

    /// `TreeNode.bind`: inserts and marks the node most recent up to the root
    func bind(to parent: PlanNode, weight: CGFloat, index: Int) {
        if self.parent != nil { unbind() }
        self.weight = weight
        attach(to: parent, index: index == INDEX_BIND_LAST ? parent.children.count : index)
        markAsMostRecent()
    }

    /// `TreeNode.markAsMostRecentChild`
    func markAsMostRecent() {
        var node = self
        while let p = node.parent {
            p.mostRecent = node
            node = p
        }
    }

    @discardableResult
    func unbind() -> (parent: PlanNode, weight: CGFloat, index: Int)? {
        guard let parent, let index = ownIndex else { return nil }
        parent.children.remove(at: index)
        if parent.mostRecent === self { parent.mostRecent = nil }
        self.parent = nil
        return (parent, weight, index)
    }

    /// `WEIGHT_AUTO` in a container: the mean of the children's weights, 1 when empty
    func autoWeight() -> CGFloat {
        children.isEmpty ? 1 : CGFloat(children.sumOfDouble { $0.weight }) / CGFloat(children.count)
    }

    /// `FrozenTreeNode.init(_:)` of the live twin: weights read along the parent's orientation, else 1
    var frozen: FrozenTreeNode {
        let frozenWeight = parent?.isContainer == true ? weight : 1
        switch kind {
            case .window(let id):
                let isFloat = parent?.isDesktop == true
                return .window(FrozenWindow(id: id, weight: frozenWeight, placement: isFloat ? placement : nil, readBackSize: isFloat ? readBackSize : nil))
            case .desktop:
                let frozen = children.map(\.frozen)
                return .desktop(FrozenDesktop(
                    key: key,
                    weight: frozenWeight,
                    floats: frozen.compactMap { if case .window(let w) = $0 { w } else { nil } },
                    groups: frozen.compactMap { if case .container(let c) = $0 { c } else { nil } },
                ))
            case .container(let layout, let orientation):
                let mru = (mostRecent ?? children.last).flatMap { node in children.firstIndex { $0 === node } }
                return .container(FrozenContainer(
                    key: key,
                    children: children.map(\.frozen),
                    layout: layout,
                    orientation: orientation,
                    weight: frozenWeight,
                    mostRecentChildIndex: mru,
                    placement: parent?.isDesktop == true ? placement : nil,
                ))
        }
    }
}

private final class PlanTree {
    var root: PlanNode
    /// Nil: the root
    private var camera: PlanNode?

    init(_ root: FrozenTreeNode, camera: DropPlanner.NodeRef?) {
        self.root = PlanNode(root)
        self.camera = camera.flatMap { ref in self.root.allNodes.first { $0.ref == ref } }
    }

    var cameraNode: PlanNode { camera ?? root }

    private func window(_ id: UInt32) -> PlanNode? { root.allNodes.first { $0.windowId == id } }

    private var desktop: PlanNode? { root.allNodes.first(where: \.isDesktop) }

    func apply(_ zone: DropZone, dragged: UInt32, layoutSize: CGSize, floatFrame: Rect?, floatArea: (FrozenTreeNode) -> Rect) {
        guard let window = window(dragged), window.parent?.isContainer == true || window.parent?.isDesktop == true else { return }
        let subject = window.tabGroup ?? window
        switch zone {
            case .split(let target, let side):
                let node: PlanNode? = switch target {
                    case .window(let id): self.window(id).map { $0.tabGroup ?? $0 }
                    case .desktop: desktop
                }
                guard let node else { return }
                dock(subject, beside: node, side: side)
            case .tab(let id):
                guard let target = self.window(id) else { return }
                group(subject, with: target)
            case .dockRoot(let side):
                dock(subject, atCameraWith: side, layoutSize: layoutSize)
            case .float:
                guard let desktop else { return }
                let frame = subject === window ? floatFrame : floatFrame.map(TabGeometry.groupRect(content:))
                if subject.parent === desktop {
                    if let frame { place(subject, at: frame, floatArea) }
                } else {
                    undock(subject)
                    subject.bind(to: desktop, weight: 1, index: INDEX_BIND_LAST)
                    place(subject, at: frame, floatArea)
                }
            case .none:
                break
        }
    }

    /// `TreeNode.placeFloat(at:)`
    private func place(_ node: PlanNode, at frame: Rect?, _ floatArea: (FrozenTreeNode) -> Rect) {
        node.readBackSize = nil
        node.placement = frame.map { FloatPlacement($0, in: floatArea(cameraNode.frozen)) }
    }

    private func undock(_ node: PlanNode) {
        let parent = node.parent
        let freed = node.weight
        node.unbind()
        guard let parent, parent.layout == .tiles else { return }
        guard let scale = DropShares.closeUpScale(remaining: parent.children.map(\.weight), freed: freed) else { return }
        for sibling in parent.children { sibling.weight = sibling.weight * scale }
    }

    private func dock(_ window: PlanNode, beside target: PlanNode, side: CardinalDirection) {
        guard window !== target, let parent = target.parent, let orientation = parent.orientation else { return }
        undock(window)
        let targetIndex = target.ownIndex.orDie()
        if orientation == side.orientation {
            if parent.layout == .tiles {
                let half = target.weight / 2
                target.weight = half
                window.bind(to: parent, weight: half, index: targetIndex + side.insertionOffset)
            } else {
                window.bind(to: parent, weight: parent.autoWeight(), index: targetIndex + side.insertionOffset)
            }
            return
        }
        let prev = target.unbind().orDie()
        let wrapper = PlanNode(.container(.tiles, side.orientation), key: nil, weight: prev.weight)
        wrapper.bind(to: parent, weight: prev.weight, index: prev.index)
        target.bind(to: wrapper, weight: 1, index: 0)
        window.bind(to: wrapper, weight: 1, index: side.isPositive ? INDEX_BIND_LAST : 0)
    }

    /// `group(_:with:)` in `mouse/DockDrop.swift`
    private func group(_ node: PlanNode, with target: PlanNode) {
        if target === node || target.tabGroup === node { return }
        let active = node.mostRecentWindow
        let tabs = node.isContainer ? node.children : [node]
        undock(node)
        let group: PlanNode
        if let existing = target.tabGroup {
            group = existing
        } else {
            let parent = target.parent.orDie()
            let placement = target.placement
            let prev = target.unbind().orDie()
            group = PlanNode(.container(.tabs, (parent.orientation ?? .v).opposite), key: nil, weight: prev.weight)
            group.bind(to: parent, weight: prev.weight, index: parent.isDesktop ? INDEX_BIND_LAST : prev.index)
            if parent.isDesktop { group.placement = placement }
            target.bind(to: group, weight: 1, index: 0)
        }
        for tab in tabs { tab.bind(to: group, weight: 1, index: INDEX_BIND_LAST) }
        active?.markAsMostRecent()
    }

    private func dock(_ window: PlanNode, atCameraWith side: CardinalDirection, layoutSize: CGSize) {
        if let camera, camera.isUnder(window) { self.camera = nil }
        var ancestor = cameraNode.parent
        while let current = ancestor {
            if current.isDesktop {
                self.camera = current
                break
            }
            ancestor = current.parent
        }
        undock(window)
        let index = side.isPositive ? INDEX_BIND_LAST : 0
        let node = cameraNode
        let isRoot = node === root
        if let orientation = node.orientation, node.layout == .tiles, orientation == side.orientation || (isRoot && node.children.count <= 1) {
            if orientation != side.orientation { node.setOrientation(side.orientation) }
            let weights = DropShares.screenEdge(
                existingCount: node.children.count,
                extent: side.orientation == .h ? layoutSize.width : layoutSize.height,
            )
            for (child, weight) in zip(node.children, weights.existing) { child.weight = weight }
            window.bind(to: node, weight: weights.new, index: index)
        } else if isRoot {
            // `createImplicitContainerAndMoveWindow`
            let newRoot = PlanNode(.container(.tiles, side.orientation), key: nil, weight: 1)
            root.bind(to: newRoot, weight: 1, index: 0)
            window.bind(to: newRoot, weight: 1, index: side.insertionOffset)
            root = newRoot
        } else {
            let parent = node.parent.orDie("A non-root camera node is inside the root container")
            let prev = node.unbind().orDie()
            let wrapper = PlanNode(.container(.tiles, side.orientation), key: nil, weight: prev.weight)
            wrapper.bind(to: parent, weight: prev.weight, index: prev.index)
            node.bind(to: wrapper, weight: 1, index: 0)
            window.bind(to: wrapper, weight: 1, index: index)
            camera = wrapper
        }
    }

    /// `Workspace.normalizeContainers`, one pass
    func normalize(_ normalization: DropPlanner.Normalization) {
        if let desktop { normalizeFloatGroups(desktop) }
        flatten(root, normalization)
        if normalization.oppositeOrientation { alternate(root) }
        if let camera, !camera.isUnder(root) { self.camera = nil }
    }

    /// `Desktop.normalizeFloatGroups`
    private func normalizeFloatGroups(_ desktop: PlanNode) {
        for group in desktop.children where group.isContainer {
            if group.children.isEmpty {
                group.unbind()
            } else if let tab = group.children.singleOrNil(), tab.windowId != nil {
                let placement = group.placement
                tab.unbind()
                group.unbind()
                tab.bind(to: desktop, weight: 1, index: INDEX_BIND_LAST)
                tab.placement = placement
                tab.readBackSize = nil
            }
        }
    }

    /// `TilingContainer.unbindEmptyAndAutoFlatten`
    private func flatten(_ container: PlanNode, _ normalization: DropPlanner.Normalization) {
        guard container.isContainer else { return }
        let isRoot = container === root
        if isRoot && container.layout == .tabs && container.children.count < 2 { container.kind = .container(.tiles, container.orientation.orDie()) }
        let flattens = normalization.flatten || container.layout == .tabs
        if let child = container.children.singleOrNil(), flattens && (child.isContainer || !isRoot) {
            if camera === container { camera = child }
            child.unbind()
            if isRoot {
                root = child
                child.weight = container.weight
            } else {
                let mru = container.parent.flatMap { $0.mostRecent ?? $0.children.last }
                let prev = container.unbind().orDie()
                child.bind(to: prev.parent, weight: prev.weight, index: prev.index)
                if mru !== container, let mru { prev.parent.mostRecent = mru }
            }
            flatten(child, normalization)
        } else {
            for child in container.children { flatten(child, normalization) }
            if container.children.isEmpty && !isRoot {
                if camera === container { camera = container.parent }
                container.unbind()
            }
        }
    }

    private func alternate(_ node: PlanNode) {
        if let orientation = node.orientation, orientation == node.parent?.orientation {
            node.setOrientation(orientation.opposite)
        }
        for child in node.children { alternate(child) }
    }
}

extension PlanNode {
    fileprivate var ref: DropPlanner.NodeRef? {
        if let windowId { return .window(windowId) }
        return key.map { .key($0) }
    }

    fileprivate func isUnder(_ ancestor: PlanNode) -> Bool {
        var node: PlanNode? = self
        while let current = node {
            if current === ancestor { return true }
            node = current.parent
        }
        return false
    }
}
