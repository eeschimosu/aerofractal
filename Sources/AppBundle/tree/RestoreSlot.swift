import AppKit
import Common

/// Where a window was before macOS minimized, full-screened or hid it (plan §7). The slot is remembered, not held
/// open: the neighbours take the space meanwhile and give it back on restore
struct RestoreSlot {
    weak var parent: NonLeafTreeNodeObject?
    let index: Int
    /// Along the parent's orientation, when the parent is a `.tiles` container
    let weight: CGFloat?
    /// Nearest window before and after the slot in the parent, for when the parent is gone
    let leftNeighbourId: UInt32?
    let rightNeighbourId: UInt32?
    /// A float's frame, restored as it was
    let floatRect: Rect?

    /// Read before `window` leaves its parent. macOS full screen is detected after the fact, when AX already reports
    /// the full-screen frame: a float's frame is then the one the layout last applied
    @MainActor
    static func of(_ window: Window, macosFullscreen: Bool) async -> RestoreSlot? {
        let floatRect: Rect? = switch true {
            case !window.isFloating: nil
            case macosFullscreen: window.lastAppliedLayoutPhysicalRect
            default: try? await window.getAxRect(.nonCancellable)
        }
        return RestoreSlot(of: window, floatRect: floatRect)
    }

    @MainActor
    init?(of window: Window, floatRect: Rect?) {
        guard let parent = window.parent, let index = window.ownIndex else { return nil }
        self.parent = parent
        self.index = index
        let container = parent as? TilingContainer
        weight = container.flatMap { $0.layout == .tiles ? window.getWeight($0.orientation) : nil }
        let siblings = parent.children
        leftNeighbourId = container != nil ? siblings[..<index].reversed().lazy.compactMap { $0.dockedWindowsRecursive.last?.windowId }.first : nil
        rightNeighbourId = container != nil ? siblings[(index + 1)...].lazy.compactMap { $0.dockedWindowsRecursive.first?.windowId }.first : nil
        self.floatRect = floatRect
    }
}

extension RestoreSlot: Equatable {
    static func == (lhs: RestoreSlot, rhs: RestoreSlot) -> Bool {
        lhs.parent === rhs.parent && lhs.index == rhs.index && lhs.weight == rhs.weight &&
            lhs.leftNeighbourId == rhs.leftNeighbourId && lhs.rightNeighbourId == rhs.rightNeighbourId && lhs.floatRect == rhs.floatRect
    }
}

extension Window {
    /// Same parent if it is still in a workspace, at the same index and weight (its siblings give the weight back);
    /// else beside the recorded neighbour on the same side, halving it; else a float on `workspace`
    @MainActor
    func restore(to slot: RestoreSlot, fallback workspace: Workspace) {
        if let parent = slot.parent as? TilingContainer, parent.nodeWorkspace != nil {
            insert(into: parent, index: min(slot.index, parent.children.count), weight: slot.weight)
            return
        }
        for (neighbourId, offset) in [(slot.leftNeighbourId, 1), (slot.rightNeighbourId, 0)] {
            guard let neighbourId, let neighbour = Window.get(byId: neighbourId), neighbour !== self,
                  let parent = neighbour.parent as? TilingContainer, parent.nodeWorkspace != nil,
                  let index = neighbour.ownIndex
            else { continue }
            if parent.layout == .tiles {
                let half = neighbour.getWeight(parent.orientation) / 2
                neighbour.setWeight(parent.orientation, half)
                bind(to: parent, adaptiveWeight: half, index: index + offset)
            } else {
                bind(to: parent, adaptiveWeight: WEIGHT_AUTO, index: index + offset)
            }
            return
        }
        bindAsFloat(to: workspace, at: slot.floatRect)
        if let rect = slot.floatRect { setAxFrame(rect.topLeftCorner, rect.size) }
    }

    @MainActor
    private func insert(into parent: TilingContainer, index: Int, weight: CGFloat?) {
        guard parent.layout == .tiles, let weight, weight > 0 else {
            bind(to: parent, adaptiveWeight: WEIGHT_AUTO, index: index)
            return
        }
        let orientation = parent.orientation
        let total = CGFloat(parent.children.sumOfDouble { $0.getWeight(orientation) })
        if total > weight {
            let scale = (total - weight) / total
            for child in parent.children { child.setWeight(orientation, child.getWeight(orientation) * scale) }
        }
        bind(to: parent, adaptiveWeight: weight, index: index)
    }
}
