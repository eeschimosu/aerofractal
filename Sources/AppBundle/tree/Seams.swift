import AppKit
import Common

/// The gap between two adjacent children of a `.tiles` container (plan §4.2). Dragging it resizes exactly those two
struct Seam: Equatable {
    let before: TreeNode
    let after: TreeNode
    let orientation: Orientation
    /// The gap strip, in the top-left-origin space of `lastAppliedLayoutPhysicalRect`
    let rect: Rect

    /// Both sides are still siblings along `orientation`; a seam from an older refresh may have lost one
    @MainActor var isLive: Bool {
        guard let parent = before.parent as? TilingContainer else { return false }
        return after.parent === parent && parent.orientation == orientation && parent.layout == .tiles
    }

    /// `11 | 12` (h) or `12 / container` (v): window ids, `container` for anything else
    @MainActor var logDescription: String {
        let name = { (node: TreeNode) in (node as? Window).map { String($0.windowId) } ?? "container" }
        return "\(name(before)) \(orientation == .h ? "|" : "/") \(name(after))"
    }

    static func == (lhs: Seam, rhs: Seam) -> Bool {
        lhs.before === rhs.before && lhs.after === rhs.after && lhs.orientation == rhs.orientation && lhs.rect == rhs.rect
    }
}

extension TreeGeometry {
    /// Every seam under `root`, a pure function of the laid-out geometry. Tab groups have none; any child of a `.tiles`
    /// container takes part, so the Desktop gets its seams as soon as it is a tile
    @MainActor
    func seams(under root: TreeNode) -> [Seam] {
        var result: [Seam] = []
        func visit(_ node: TreeNode) {
            guard let container = node as? TilingContainer else { return }
            if container.layout == .tiles, let bounds = frame(of: container)?.physical {
                for (before, after) in zip(container.children, container.children.dropFirst()) {
                    guard let a = frame(of: before)?.physical, let b = frame(of: after)?.physical else { continue }
                    let rect = switch container.orientation {
                        case .h: Rect(topLeftX: a.maxX, topLeftY: bounds.minY, width: b.minX - a.maxX, height: bounds.height)
                        case .v: Rect(topLeftX: bounds.minX, topLeftY: a.maxY, width: bounds.width, height: b.minY - a.maxY)
                    }
                    result.append(Seam(before: before, after: after, orientation: container.orientation, rect: rect))
                }
            }
            container.children.forEach(visit)
        }
        visit(root)
        return result
    }
}

extension Workspace {
    /// Seams of what the camera shows
    @MainActor var seams: [Seam] { layoutGeometry.seams(under: cameraNode) }
}

/// One seam drag: the two weights move against each other and their sum stays constant (plan §4.2)
struct SeamDrag {
    static let minLength: CGFloat = 120

    let seam: Seam
    let startBefore: CGFloat
    let startAfter: CGFloat
    /// Smallest weights that keep `minLength` of physical length, or a window's cached minimum size along the seam when
    /// that is larger, once each side's share of the inner gap is taken off. A side already below its cached minimum
    /// (collapsed) keeps its starting length as the floor, so the first move doesn't jump it
    let minBefore: CGFloat
    let minAfter: CGFloat

    @MainActor
    init(_ seam: Seam, innerGap: CGFloat, minLength: CGFloat = SeamDrag.minLength) {
        self.seam = seam
        startBefore = seam.before.getWeight(seam.orientation)
        startAfter = seam.after.getWeight(seam.orientation)
        let gapBefore = Self.gapShare(of: seam.before, innerGap), gapAfter = Self.gapShare(of: seam.after, innerGap)
        minBefore = Self.minLength(of: seam.before, seam.orientation, atLeast: minLength, start: startBefore - gapBefore) + gapBefore
        minAfter = Self.minLength(of: seam.after, seam.orientation, atLeast: minLength, start: startAfter - gapAfter) + gapAfter
    }

    @MainActor
    private static func minLength(of node: TreeNode, _ orientation: Orientation, atLeast floor: CGFloat, start: CGFloat) -> CGFloat {
        guard let window = node as? Window, let size = MinSizeCache.shared.minSize(of: window) else { return floor }
        return max(floor, min(orientation == .h ? size.width : size.height, start))
    }

    /// Same split as `TreeGeometry.placeTiles`: half a gap at either end, a whole one in the middle
    @MainActor
    private static func gapShare(of node: TreeNode, _ gap: CGFloat) -> CGFloat {
        guard let index = node.ownIndex, let count = node.parent?.children.count else { return gap }
        return gap - (index == 0 ? gap / 2 : 0) - (index == count - 1 ? gap / 2 : 0)
    }

    /// `delta` along the seam's orientation, positive to the right or down
    func weights(forDelta delta: CGFloat) -> (before: CGFloat, after: CGFloat) {
        let total = startBefore + startAfter
        guard total >= minBefore + minAfter else { return (startBefore, startAfter) }
        let before = min(max(startBefore + delta, minBefore), total - minAfter)
        return (before, total - before)
    }

    @MainActor
    func apply(delta: CGFloat) {
        guard seam.isLive else { return }
        let (before, after) = weights(forDelta: delta)
        seam.before.setWeight(seam.orientation, before)
        seam.after.setWeight(seam.orientation, after)
    }
}
