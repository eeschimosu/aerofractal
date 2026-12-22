import AppKit
import Common

@MainActor
private var moveWithMouseTask: Task<(), any Error>? = nil

func movedObs(_: AXObserver, ax: AXUIElement, notif: CFString, _: UnsafeMutableRawPointer?) {
    let windowId = ax.containingWindowId()
    let notif = notif as String
    Task.startUnstructured { @MainActor in
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        guard let windowId, let window = Window.get(byId: windowId), try await isManipulatedWithMouse(window) else {
            scheduleCancellableCompleteRefreshSession(.ax(notif))
            return
        }
        if SeamController.shared.drag != nil { return } // Our own relayout under the seam drag's held button
        if try await isOwnFrameEcho(window) { return }
        let axRect = try await window.getAxRect(.cancellable)
        switch gateMove(window, axRect: axRect, down: MouseDownTracker.shared.last, at: mouseLocation) {
            case .undecided, .resize: return
            case .dockDrag, .move: break
        }
        moveWithMouseTask?.cancel()
        moveWithMouseTask = Task.startUnstructured {
            try checkCancellation()
            try await runLightSession(.ax(notif), token) {
                try await moveWithMouse(window)
            }
        }
    }
}

enum MoveKind: Equatable {
    /// The origin has not moved more than 2 pt yet: a slow-start edge resize and a title-bar drag look alike
    case undecided
    /// Title-bar grab, size unchanged: the drag session gets the move and may dock the window
    case dockDrag
    /// Size unchanged but grabbed below the title strip: moves like before, never docks
    case move
    /// The size changed: an edge resize that moved the origin. Left to `resizedObs`
    case resize
}

/// Plan §4.1: only a title-bar grab with the window's size unchanged since mouse-down starts a dock drag
enum MoveGate {
    static let sizeTolerance: CGFloat = 2
    /// Covers 28 pt title bars and unified toolbars
    static let titleStrip: CGFloat = 52

    /// `before` is the frame at mouse-down when the tracker saw this window under the pointer, else the last applied layout rect
    static func classify(_ windowId: UInt32, axRect: Rect?, down: MouseDown?, lastApplied: Rect?) -> MoveKind {
        let before = (down?.windowId == windowId ? down?.windowFrame : nil) ?? lastApplied
        guard let before, let axRect else { return .move }
        if abs(axRect.minX - before.minX) <= sizeTolerance && abs(axRect.minY - before.minY) <= sizeTolerance { return .undecided }
        if abs(axRect.width - before.width) > sizeTolerance || abs(axRect.height - before.height) > sizeTolerance { return .resize }
        guard let down else { return .move }
        let inTitleStrip = down.point.x >= before.minX && down.point.x < before.maxX &&
            down.point.y >= before.minY && down.point.y < before.minY + titleStrip
        return inTitleStrip ? .dockDrag : .move
    }
}

@MainActor private var lastLoggedMove: (windowId: UInt32, kind: MoveKind, down: MouseDown?)?
/// Once a mouse-down is seen resizing a window it stays a resize: a top-edge resize starts in the title strip, and one AX
/// move with a lagging size must not turn it into a dock drag
@MainActor private var latchedResize: (windowId: UInt32, down: MouseDown?)?

/// Classifies one AX move under the left button and hands title-bar drags to the drag session
@MainActor
func gateMove(
    _ window: Window,
    axRect: Rect?,
    down: MouseDown?,
    at point: CGPoint,
    startDrag: @MainActor (Window, CGPoint) -> Void = { AxDragEventSource.shared.windowMoved($0, at: $1) },
) -> MoveKind {
    let latched = latchedResize.map { $0.windowId == window.windowId && $0.down == down } ?? false
    let kind = latched ? .resize : MoveGate.classify(window.windowId, axRect: axRect, down: down, lastApplied: window.lastAppliedLayoutPhysicalRect)
    if kind == .resize { latchedResize = (window.windowId, down) }
    if lastLoggedMove.map({ $0.windowId != window.windowId || $0.kind != kind || $0.down != down }) ?? true {
        lastLoggedMove = (window.windowId, kind, down)
        dockLog.notice("""
            move \(window.windowId): \(String(describing: kind), privacy: .public) \
            ax \(String(describing: axRect?.size), privacy: .public) \
            down \(String(describing: down?.windowId == window.windowId ? down?.windowFrame?.size : nil), privacy: .public) \
            lastApplied \(String(describing: window.lastAppliedLayoutPhysicalRect?.size), privacy: .public)
            """)
    }
    if kind == .dockDrag { startDrag(window, point) }
    return kind
}

@MainActor
func moveWithMouse(_ window: Window, at point: CGPoint = mouseLocation) async throws {
    resetClosedWindowsCache()
    switch window.windowParentCases {
        case .desktop:
            try await moveFloatingWindow(window)
        case .macosFullscreenWindowsContainer, .macosMinimizedWindowsContainer, .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
            return // Unconventional windows can't be moved with mouse
        case .tilingContainer(let group) where group.isFloatingGroup:
            try await moveFloatingGroup(group, by: window)
        case .tilingContainer:
            moveTilingWindow(window, at: point)
        case .unbound: return
    }
}

/// A floating group moves as one unit: its active tab is the window under the pointer, the strip sits on top of it
@MainActor
private func moveFloatingGroup(_ group: TilingContainer, by window: Window) async throws {
    currentlyManipulatedWithMouseWindowId = window.windowId
    guard let rect = try await window.getAxRect(.cancellable) else { return }
    let groupRect = TabGeometry.groupRect(content: rect)
    let targetWorkspace = rect.center.monitorApproximation.activeWorkspace
    if targetWorkspace != group.nodeWorkspace {
        group.bindAsFloat(to: targetWorkspace, at: groupRect)
    } else {
        group.placeFloat(at: groupRect)
    }
}

@MainActor
private func moveFloatingWindow(_ window: Window) async throws {
    // The mouse owns the float until mouse-up: layout and the stage leave it where the pointer puts it
    currentlyManipulatedWithMouseWindowId = window.windowId
    guard let rect = try await window.getAxRect(.cancellable) else { return }
    let targetWorkspace = rect.center.monitorApproximation.activeWorkspace
    if targetWorkspace != window.nodeWorkspace {
        window.bindAsFloat(to: targetWorkspace, at: rect)
    } else {
        window.placeFloat(at: rect)
    }
}

@MainActor
func moveTilingWindow(_ window: Window, at mouseLocation: CGPoint = mouseLocation) {
    currentlyManipulatedWithMouseWindowId = window.windowId
    // With a dock sink the tree stays put during the drag; the drop op moves the window once, at mouse-up
    if DragSession.shared.sink != nil { return }
    let targetWorkspace = mouseLocation.monitorApproximation.activeWorkspace
    let swapTarget = mouseLocation
        .findWindowRecursively(in: targetWorkspace.rootTilingContainer, virtual: false)?
        .takeIf { $0 != window }
    if targetWorkspace != window.nodeWorkspace { // Move window to a different monitor
        let index: Int = if let swapTarget, let parent = swapTarget.parent as? TilingContainer, let targetRect = swapTarget.lastAppliedLayoutPhysicalRect {
            mouseLocation.getProjection(parent.orientation) >= targetRect.center.getProjection(parent.orientation)
                ? swapTarget.ownIndex.orDie() + 1
                : swapTarget.ownIndex.orDie()
        } else {
            0
        }
        window.bind(
            to: swapTarget?.parent ?? targetWorkspace.rootTilingContainer,
            adaptiveWeight: WEIGHT_AUTO,
            index: index,
        )
    } else if let swapTarget {
        swapWindows(mruDominant: window, swapTarget)
    }
}

@MainActor
func swapWindows(mruDominant window1: Window, _ window2: Window) {
    if window1 == window2 { return }

    let binding2 = window2.unbindFromParent()
    let binding1 = window1.unbindFromParent()

    window2.bind(to: binding1.parent, adaptiveWeight: binding1.adaptiveWeight, index: binding1.index)
    window1.bind(to: binding2.parent, adaptiveWeight: binding2.adaptiveWeight, index: binding2.index)
}

extension CGPoint {
    @MainActor
    func findWindowRecursively(in tree: TilingContainer, virtual: Bool) -> Window? {
        let point = self
        let target: TreeNode? = switch tree.layout {
            case .tiles:
                tree.children.first(where: {
                    (virtual ? $0.lastAppliedLayoutVirtualRect : $0.lastAppliedLayoutPhysicalRect)?.contains(point) == true
                })
            case .tabs:
                tree.mostRecentChild // A tab group is one window: its active tab
        }
        guard let target else { return nil }
        return switch target.tilingTreeNodeCasesOrDie() {
            case .window(let window): window
            case .tilingContainer(let container): findWindowRecursively(in: container, virtual: virtual)
            case .desktop: nil
        }
    }
}
