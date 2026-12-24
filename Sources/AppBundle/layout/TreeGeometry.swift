import AppKit
import Common

/// Pure layout: the rects and normalized weights `layoutWorkspace` applies, computed without touching the tree or AX
struct TreeGeometry {
    struct Frame: Equatable {
        let physical: Rect // with real inner gaps
        let virtual: Rect // as if inner gaps were always zero
    }

    private(set) var frames: [ObjectIdentifier: Frame] = [:] // containers, the Desktop and the workspace
    private(set) var windows: [UInt32: Frame] = [:]
    /// Along the parent's orientation, only for children of `.tiles` containers
    private(set) var weights: [ObjectIdentifier: CGFloat] = [:]
    private(set) var windowWeights: [UInt32: CGFloat] = [:]
    /// The rect a Desktop's placements are fractions of. Plan §2.2
    private(set) var floatAreas: [ObjectIdentifier: Rect] = [:]
    /// The rect the layout fills and the visible rect around it. Nil: float areas are the Desktop's own rect
    private var bounds: (layout: Rect, visible: Rect)? = nil

    var windowFrames: [UInt32: Rect] { windows.mapValues(\.physical) }

    func frame(of node: TreeNode) -> Frame? {
        if let window = node as? Window { return windows[window.windowId] }
        return frames[ObjectIdentifier(node)]
    }

    func floatArea(of desktop: Desktop) -> Rect? { floatAreas[ObjectIdentifier(desktop)] }

    /// A Desktop's float area takes in the outer gaps on every edge where its tile touches the layout rect, so a window
    /// that fills the visible rect or touches its edge at first run keeps its frame (plan §2.2, acceptance row 1)
    static func floatArea(desktop: Rect, layout: Rect, visible: Rect) -> Rect {
        let tolerance: CGFloat = 0.5
        let minX = abs(desktop.minX - layout.minX) < tolerance ? visible.minX : desktop.minX
        let minY = abs(desktop.minY - layout.minY) < tolerance ? visible.minY : desktop.minY
        let maxX = abs(desktop.maxX - layout.maxX) < tolerance ? visible.maxX : desktop.maxX
        let maxY = abs(desktop.maxY - layout.maxY) < tolerance ? visible.maxY : desktop.maxY
        return Rect(topLeftX: minX, topLeftY: minY, width: maxX - minX, height: maxY - minY)
    }

    func weight(of node: TreeNode) -> CGFloat? {
        if let window = node as? Window { return windowWeights[window.windowId] }
        return weights[ObjectIdentifier(node)]
    }

    /// The live tree: freezes `node` (the camera node for a workspace) and lays out the snapshot
    @MainActor
    init(_ node: TreeNode, _ point: CGPoint, width: CGFloat, height: CGFloat, virtual: Rect, visible: Rect? = nil, innerGaps: ResolvedGaps.Inner) {
        var node = node
        bounds = visible.map { (Rect(topLeftX: point.x, topLeftY: point.y, width: width, height: height), $0) }
        if let workspace = node as? Workspace {
            let layout = Rect(topLeftX: point.x, topLeftY: point.y, width: width, height: height)
            frames[ObjectIdentifier(workspace)] = Frame(physical: layout, virtual: virtual)
            node = workspace.cameraNode
            if let camera = workspace.cameraRect {
                // The rect camera: the root in the rect that maps the camera onto the layout rect, as one picture
                let canvas = RectCamera.canvas(for: camera, layout: layout)
                bounds = bounds.map { (canvas, Self.transform($0.visible, from: layout, to: canvas)) }
                place(FrozenTreeNode(node), canvas.topLeftCorner, width: canvas.width, height: canvas.height, virtual: Self.transform(virtual, from: layout, to: canvas), innerGaps)
                return
            }
        }
        place(FrozenTreeNode(node), point, width: width, height: height, virtual: virtual, innerGaps)
    }

    /// A snapshot. Nodes are keyed by their `key`, windows by id
    init(_ node: FrozenTreeNode, _ point: CGPoint, width: CGFloat, height: CGFloat, virtual: Rect, visible: Rect? = nil, innerGaps: ResolvedGaps.Inner) {
        bounds = visible.map { (Rect(topLeftX: point.x, topLeftY: point.y, width: width, height: height), $0) }
        place(node, point, width: width, height: height, virtual: virtual, innerGaps)
    }

    /// Maps `source` onto `target` (separate x/y scale) and applies the same mapping to `rect`
    static func transform(_ rect: Rect, from source: Rect, to target: Rect) -> Rect {
        guard source.width > 0, source.height > 0 else { return rect }
        let sx = target.width / source.width
        let sy = target.height / source.height
        return Rect(
            topLeftX: target.topLeftX + (rect.topLeftX - source.topLeftX) * sx,
            topLeftY: target.topLeftY + (rect.topLeftY - source.topLeftY) * sy,
            width: rect.width * sx,
            height: rect.height * sy,
        )
    }

    private mutating func place(
        _ node: FrozenTreeNode,
        _ point: CGPoint,
        width: CGFloat,
        height: CGFloat,
        virtual: Rect,
        _ innerGaps: ResolvedGaps.Inner,
    ) {
        let frame = Frame(physical: Rect(topLeftX: point.x, topLeftY: point.y, width: width, height: height), virtual: virtual)
        switch node {
            case .window(let window):
                windows[window.id] = frame
            case .desktop(let desktop):
                let area = bounds.map { Self.floatArea(desktop: frame.physical, layout: $0.layout, visible: $0.visible) } ?? frame.physical
                if let key = desktop.key {
                    frames[key] = frame
                    floatAreas[key] = area
                }
                // Plan §2.2: floats scale with the Desktop, size and position
                for float in desktop.floats {
                    guard let rect = float.placement?.rect(in: area, readBackSize: float.readBackSize) else { continue }
                    windows[float.id] = Frame(physical: rect, virtual: rect)
                }
                // A floating group scales the same way, as one rect; its tabs are placed inside it
                for group in desktop.groups {
                    let rect = group.placement?.rect(in: area) ?? area
                    place(.container(group), rect.topLeftCorner, width: rect.width, height: rect.height, virtual: rect, innerGaps)
                }
            case .container(let container):
                if let key = container.key { frames[key] = frame }
                switch container.layout {
                    case .tiles: placeTiles(container, point, width: width, height: height, virtual: virtual, innerGaps)
                    case .tabs: placeTabs(container, point, width: width, height: height, virtual: virtual, innerGaps)
                }
        }
    }

    private mutating func setWeight(_ node: FrozenTreeNode, _ weight: CGFloat) {
        switch node {
            case .window(let window): windowWeights[window.id] = weight
            case .desktop(let desktop): if let key = desktop.key { weights[key] = weight }
            case .container(let container): if let key = container.key { weights[key] = weight }
        }
    }

    private mutating func placeTiles(
        _ container: FrozenContainer,
        _ point: CGPoint,
        width: CGFloat,
        height: CGFloat,
        virtual: Rect,
        _ innerGaps: ResolvedGaps.Inner,
    ) {
        let orientation = container.orientation
        let children = container.children
        var point = point
        var virtualPoint = virtual.topLeftCorner

        let available = orientation == .h ? width : height
        guard let delta = (available - CGFloat(children.sumOfDouble { $0.weight }))
            .div(children.count) else { return }

        let additiveWeights = children.map { $0.weight + delta }
        let resolvedWeights: [CGFloat]
        if available > 0, additiveWeights.contains(where: { $0 <= 0 }) {
            let positive = children.map { max($0.weight, 1) }
            let sum = positive.reduce(0, +)
            resolvedWeights = positive.map { available * ($0 / sum) }
        } else {
            resolvedWeights = additiveWeights
        }

        let lastIndex = children.indices.last
        for (i, child) in children.enumerated() {
            let weight = resolvedWeights[i]
            setWeight(child, weight)
            let rawGap = innerGaps.get(orientation).toDouble()
            // Gaps. Consider 4 cases:
            // 1. Multiple children. Layout first child
            // 2. Multiple children. Layout last child
            // 3. Multiple children. Layout child in the middle
            // 4. Single child
            let gap = rawGap - (i == 0 ? rawGap / 2 : 0) - (i == lastIndex ? rawGap / 2 : 0)
            place(
                child,
                i == 0 ? point : point.addingOffset(orientation, rawGap / 2),
                width: orientation == .h ? weight - gap : width,
                height: orientation == .v ? weight - gap : height,
                virtual: Rect(
                    topLeftX: virtualPoint.x,
                    topLeftY: virtualPoint.y,
                    width: orientation == .h ? weight : width,
                    height: orientation == .v ? weight : height,
                ),
                innerGaps,
            )
            virtualPoint = virtualPoint.addingOffset(orientation, weight)
            point = point.addingOffset(orientation, weight)
        }
    }

    /// Every tab gets the group's rect below the strip: the active one is laid out there, the others park and keep the
    /// same rect so the stage can draw any of them in the group's place (plan v0.5). No weights: tabs don't share space
    private mutating func placeTabs(
        _ container: FrozenContainer,
        _ point: CGPoint,
        width: CGFloat,
        height: CGFloat,
        virtual: Rect,
        _ innerGaps: ResolvedGaps.Inner,
    ) {
        let content = TabGeometry.contentRect(group: Rect(topLeftX: point.x, topLeftY: point.y, width: width, height: height))
        let virtualContent = TabGeometry.contentRect(group: virtual)
        for child in container.children {
            place(child, content.topLeftCorner, width: content.width, height: content.height, virtual: virtualContent, innerGaps)
        }
    }
}

extension Workspace {
    /// What `layoutWorkspace` applies: the workspace and its camera subtree
    @MainActor var layoutGeometry: TreeGeometry { geometry(of: self) }

    /// The whole tiling tree laid out as if the camera were nil, in the same rect
    @MainActor var canvasGeometry: TreeGeometry { geometry(of: rootTilingContainer) }

    /// Target rect of every tiled window: in-camera windows get their layout rect, off-camera windows get their canvas
    /// rect mapped by the transform that takes the camera's canvas rect onto its layout rect (they land off-screen)
    @MainActor var cameraTargets: [UInt32: Rect] {
        let layout = layoutGeometry
        guard let cameraRoot else { return layout.windowFrames }
        let canvas = canvasGeometry
        guard let source = canvas.frame(of: cameraRoot)?.physical, let target = layout.frame(of: cameraRoot)?.physical else {
            return layout.windowFrames
        }
        var result = layout.windowFrames
        for window in windowsToPark where !isInCamera(window) {
            if let rect = canvas.frame(of: window)?.physical {
                result[window.windowId] = TreeGeometry.transform(rect, from: source, to: target)
            }
        }
        return result
    }

    /// The rect the root (or the camera node) is laid out in
    @MainActor var layoutRect: Rect {
        let rect = workspaceMonitor.visibleRectPaddedByOuterGaps
        // If monitors are aligned vertically and the monitor below has smaller width, then macOS may not allow the
        // window on the upper monitor to take full width. rect.height - 1 resolves this problem
        // But I also faced this problem in monitors horizontal configuration. ¯\_(ツ)_/¯
        return Rect(topLeftX: rect.topLeftX, topLeftY: rect.topLeftY, width: rect.width, height: rect.height - 1)
    }

    /// `frozen` laid out in this workspace's rect, as if it were the camera node
    @MainActor func geometry(of frozen: FrozenTreeNode) -> TreeGeometry {
        let rect = layoutRect
        return TreeGeometry(
            frozen,
            rect.topLeftCorner,
            width: rect.width,
            height: rect.height,
            virtual: workspaceMonitor.visibleRectPaddedByOuterGaps,
            visible: workspaceMonitor.visibleRect,
            innerGaps: ResolvedGaps(gaps: config.gaps, monitor: workspaceMonitor).inner,
        )
    }

    @MainActor private func geometry(of node: TreeNode) -> TreeGeometry {
        let rect = layoutRect
        return TreeGeometry(
            node,
            rect.topLeftCorner,
            width: rect.width,
            height: rect.height,
            virtual: workspaceMonitor.visibleRectPaddedByOuterGaps,
            visible: workspaceMonitor.visibleRect,
            innerGaps: ResolvedGaps(gaps: config.gaps, monitor: workspaceMonitor).inner,
        )
    }
}
