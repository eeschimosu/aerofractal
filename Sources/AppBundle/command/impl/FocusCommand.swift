import AppKit
import Common

struct FocusCommand: Command {
    let args: FocusCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        if case .treeLevel(let level) = args.target {
            return moveSelection(level, target, io)
        }
        if let window = target.windowOrNil, await shouldFailBecauseFullscreen_nonCancellable(
            window: window,
            failIfMacosNativeFullscreen: args.failIfMacosNativeFullscreen,
        ) {
            return .fail
        }
        // todo bug: floating windows break mru
        let floatsSeenAsTiling = args.floatingAsTiling ? await makeFloatingWindowsSeenAsTiling(workspace: target.workspace) : nil
        defer {
            if let floatsSeenAsTiling {
                restoreFloatingWindows(floatsSeenAsTiling, workspace: target.workspace)
            }
        }

        switch args.target {
            case .treeLevel:
                return .fail(io.err(bugPrompt("Must be handled above")))
            case .direction(let direction):
                let window = target.windowOrNil
                let workspace = target.workspace
                let confineToCamera = window.map { workspace.isInCamera($0) } ?? false
                if let (parent, ownIndex) = window?.closestParent(hasChildrenInDirection: direction, withLayout: nil),
                   !confineToCamera || workspace.isInCamera(parent)
                {
                    // An empty Desktop has no window to focus: it is a boundary
                    guard let windowToFocus = parent.children[ownIndex + direction.focusOffset]
                        .findLeafWindowRecursive(snappedTo: direction.opposite) else { return hitWorkspaceBoundaries(target, io, args, direction) }
                    return .from(bool: windowToFocus.focusWindow())
                } else {
                    return hitWorkspaceBoundaries(target, io, args, direction)
                }
            case .windowId(let windowId):
                if let windowToFocus = Window.get(byId: windowId) {
                    return .from(bool: windowToFocus.focusWindow())
                } else {
                    return .fail(io.err("Can't find window with ID \(windowId)"))
                }
            case .dfsIndex(let dfsIndex):
                if let windowToFocus = target.workspace.rootTilingContainer.dockedWindowsRecursive.getOrNil(atIndex: Int(dfsIndex)) {
                    return .from(bool: windowToFocus.focusWindow())
                } else {
                    return .fail(io.err("Can't find window with DFS index \(dfsIndex)"))
                }
            case .dfsRelative(let nextPrev):
                let windows = target.workspace.cameraNode.dockedWindowsRecursive
                guard let currentIndex = windows.firstIndex(where: { $0 == target.windowOrNil }) else {
                    return .fail
                }
                var targetIndex = switch nextPrev {
                    case .dfsNext: currentIndex + 1
                    case .dfsPrev: currentIndex - 1
                }
                if !(0 ..< windows.count).contains(targetIndex) {
                    switch args.boundariesAction {
                        case .stop: return .succ
                        case .fail: return .fail
                        case .wrapAroundTheWorkspace: targetIndex = (targetIndex + windows.count) % windows.count
                        case .wrapAroundAllMonitors: return .fail(io.err(bugPrompt("Must be discarded by args parser")))
                    }
                }
                return .from(bool: windows[targetIndex].focusWindow())
        }
    }
}

@MainActor private func hitWorkspaceBoundaries(
    _ target: LiveFocus,
    _ io: CmdIo,
    _ args: FocusCmdArgs,
    _ direction: CardinalDirection,
) -> BinaryExitCode {
    switch args.boundaries {
        case .workspace:
            return switch args.boundariesAction {
                case .stop: .succ
                case .fail: .fail
                case .wrapAroundTheWorkspace: wrapAroundTheWorkspace(target, io, direction)
                case .wrapAroundAllMonitors: .fail(io.err("Must be discarded by args parser"))
            }
        case .allMonitorsOuterFrame:
            let currentMonitor = target.workspace.workspaceMonitor
            guard let (monitors, index) = currentMonitor.findRelativeMonitor(inDirection: direction) else {
                return .fail(io.err(bugPrompt("Should never happen. Can't find the current monitor")))
            }

            if let targetMonitor = monitors.getOrNil(atIndex: index) {
                return .from(bool: targetMonitor.activeWorkspace.focusWorkspace())
            } else {
                guard let wrapped = monitors.get(wrappingIndex: index) else { return .fail(io.err(bugPrompt("\(index) \(monitors)"))) }
                return hitAllMonitorsOuterFrameBoundaries(target, io, args, direction, wrapped)
            }
    }
}

@MainActor private func hitAllMonitorsOuterFrameBoundaries(
    _ target: LiveFocus,
    _ io: CmdIo,
    _ args: FocusCmdArgs,
    _ direction: CardinalDirection,
    _ wrappedMonitor: Monitor,
) -> BinaryExitCode {
    switch args.boundariesAction {
        case .stop:
            return .succ
        case .fail:
            return .fail
        case .wrapAroundTheWorkspace:
            return wrapAroundTheWorkspace(target, io, direction)
        case .wrapAroundAllMonitors:
            wrappedMonitor.activeWorkspace.findLeafWindowRecursive(snappedTo: direction.opposite)?.markAsMostRecentChild()
            return .from(bool: wrappedMonitor.activeWorkspace.focusWorkspace())
    }
}

@MainActor private func wrapAroundTheWorkspace(_ target: LiveFocus, _ io: CmdIo, _ direction: CardinalDirection) -> BinaryExitCode {
    guard let windowToFocus = target.workspace.cameraNode.findLeafWindowRecursive(snappedTo: direction.opposite) else {
        return .fail(io.err(noWindowIsFocused))
    }
    return .from(bool: windowToFocus.focusWindow())
}

/// The floats take the Desktop's slot while the command runs, ordered by their centres along the slot's parent
@MainActor private func makeFloatingWindowsSeenAsTiling(workspace: Workspace) async -> FloatsSeenAsTiling? {
    guard let desktop = workspace.existingDesktop, let parent = desktop.parent as? TilingContainer, !desktop.floats.isEmpty else {
        return nil // A hidden Desktop's floats are parked
    }
    let mruBefore = workspace.mostRecentWindowRecursive
    defer {
        mruBefore?.markAsMostRecentChild()
    }
    var floats: [(window: Window, center: CGPoint, adaptiveWeight: CGFloat)] = []
    for window in desktop.floats {
        // todo bug: we shouldn't access ax api here. What if the window was moved but it wasn't committed to ax yet?
        // Every float must leave the Desktop before the Desktop leaves the tree
        let center = (try? await window.getCenter(.nonCancellable)) ?? window.lastAppliedLayoutPhysicalRect?.center ?? .zero
        floats.append((window, center, window.unbindFromParent().adaptiveWeight))
    }
    let desktopBinding = desktop.unbindFromParent()
    for (offset, float) in floats.sortedBy({ $0.center.getProjection(parent.orientation) }).enumerated() {
        float.window.bind(to: parent, adaptiveWeight: 1, index: desktopBinding.index + offset)
    }
    return FloatsSeenAsTiling(desktop: desktop, desktopBinding: desktopBinding, floats: floats.map { ($0.window, $0.adaptiveWeight) })
}

@MainActor private func restoreFloatingWindows(_ seen: FloatsSeenAsTiling, workspace: Workspace) {
    let mruBefore = workspace.mostRecentWindowRecursive
    defer {
        mruBefore?.markAsMostRecentChild()
    }
    let binding = seen.desktopBinding
    seen.desktop.bind(to: binding.parent, adaptiveWeight: binding.adaptiveWeight, index: binding.index)
    for float in seen.floats {
        float.window.bind(to: seen.desktop, adaptiveWeight: float.adaptiveWeight, index: INDEX_BIND_LAST)
    }
}

private struct FloatsSeenAsTiling {
    let desktop: Desktop
    let desktopBinding: BindingData
    let floats: [(window: Window, adaptiveWeight: CGFloat)]
}

extension TreeNode {
    @MainActor
    func findLeafWindowRecursive(snappedTo direction: CardinalDirection) -> Window? {
        switch nodeCases {
            case .workspace(let workspace):
                return workspace.rootTilingContainer.findLeafWindowRecursive(snappedTo: direction)
            case .window(let window):
                return window
            case .tilingContainer(let container):
                if direction.orientation == container.orientation {
                    return (direction.isPositive ? container.children.last : container.children.first)?
                        .findLeafWindowRecursive(snappedTo: direction)
                } else {
                    return mostRecentChild?.findLeafWindowRecursive(snappedTo: direction)
                }
            case .desktop(let desktop):
                return desktop.mostRecentWindowRecursive
            case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer,
                 .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
                die("Impossible")
        }
    }
}
