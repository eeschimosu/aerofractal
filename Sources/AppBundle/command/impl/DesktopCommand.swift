import AppKit
import Common

struct DesktopCommand: Command {
    let args: DesktopCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        let hide = switch args.action.val {
            case .hide: true
            case .show: false
            case .toggle: workspace.existingDesktop.map { !$0.isHidden } ?? false
        }
        if hide {
            return workspace.hideDesktop() ? .succ : .fail(io.err("The Desktop is the only thing on the monitor"))
        }
        workspace.showDesktop()
        return .succ
    }
}

/// Where a hidden Desktop goes back (plan §2.4)
private struct DesktopSlot {
    weak var desktop: Desktop?
    weak var parent: TilingContainer?
    let index: Int
    /// Along the parent's orientation, when the parent is a `.tiles` container
    let weight: CGFloat?
    /// Nearest docked window before and after the slot, for when the parent is gone
    let leftNeighbourId: UInt32?
    let rightNeighbourId: UInt32?
}

@MainActor private var desktopSlots: [DesktopSlot] = []

extension Workspace {
    /// Unbinds the Desktop from the layout and binds it to the workspace: its floats park and the docked windows take
    /// its space. Refused when nothing else is docked, since nothing would be left on screen
    @MainActor func hideDesktop() -> Bool {
        guard let desktop = existingDesktop, !desktop.isHidden else { return true }
        if rootTilingContainer.dockedWindowsRecursive.isEmpty { return false }
        guard let parent = desktop.parent as? TilingContainer, let index = desktop.ownIndex else { return false }
        let siblings = parent.children
        let slot = DesktopSlot(
            desktop: desktop,
            parent: parent,
            index: index,
            weight: parent.layout == .tiles ? desktop.getWeight(parent.orientation) : nil,
            leftNeighbourId: siblings[..<index].reversed().lazy.compactMap { $0.dockedWindowsRecursive.last?.windowId }.first,
            rightNeighbourId: siblings[(index + 1)...].lazy.compactMap { $0.dockedWindowsRecursive.first?.windowId }.first,
        )
        desktopSlots.removeAll { $0.desktop == nil || $0.desktop === desktop }
        desktopSlots.append(slot)
        desktop.bind(to: self, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
        if let focused = focus.windowOrNil, focused.parent === desktop {
            _ = rootTilingContainer.mostRecentDockedWindowRecursive?.focusWindow()
        }
        return true
    }

    /// Rebinds a hidden Desktop at its recorded slot. If the parent is gone, beside the recorded neighbour, halving it.
    /// Else at index 0 of the root
    @MainActor func showDesktop() {
        let desktop = desktop
        guard desktop.isHidden else { return }
        let slot = desktopSlots.first { $0.desktop === desktop }
        desktopSlots.removeAll { $0.desktop == nil || $0.desktop === desktop }
        if let slot, let parent = slot.parent, parent.nodeWorkspace === self {
            insert(desktop, into: parent, index: min(slot.index, parent.children.count), weight: slot.weight)
            return
        }
        for (neighbourId, offset) in [(slot?.leftNeighbourId, 1), (slot?.rightNeighbourId, 0)] {
            guard let neighbourId, let neighbour = Window.get(byId: neighbourId),
                  let parent = neighbour.parent as? TilingContainer, parent.nodeWorkspace === self,
                  let index = neighbour.ownIndex
            else { continue }
            if parent.layout == .tiles {
                let half = neighbour.getWeight(parent.orientation) / 2
                neighbour.setWeight(parent.orientation, half)
                desktop.bind(to: parent, adaptiveWeight: half, index: index + offset)
            } else {
                desktop.bind(to: parent, adaptiveWeight: WEIGHT_AUTO, index: index + offset)
            }
            return
        }
        desktop.bind(to: rootTilingContainer, adaptiveWeight: WEIGHT_AUTO, index: 0)
    }

    /// The siblings give `weight` back in proportion to their own
    @MainActor private func insert(_ desktop: Desktop, into parent: TilingContainer, index: Int, weight: CGFloat?) {
        guard parent.layout == .tiles, let weight, weight > 0 else {
            desktop.bind(to: parent, adaptiveWeight: WEIGHT_AUTO, index: index)
            return
        }
        let orientation = parent.orientation
        let total = CGFloat(parent.children.sumOfDouble { $0.getWeight(orientation) })
        if total > weight {
            let scale = (total - weight) / total
            for child in parent.children { child.setWeight(orientation, child.getWeight(orientation) * scale) }
        }
        desktop.bind(to: parent, adaptiveWeight: weight, index: index)
    }
}
