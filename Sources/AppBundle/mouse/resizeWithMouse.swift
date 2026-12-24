import AppKit
import Common

@MainActor
private var resizeWithMouseTask: Task<(), any Error>? = nil

func resizedObs(_: AXObserver, ax: AXUIElement, notif: CFString, _: UnsafeMutableRawPointer?) {
    let notif = notif as String
    let windowId = ax.containingWindowId()
    Task.startUnstructured { @MainActor in
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        guard let windowId, let window = Window.get(byId: windowId), try await isManipulatedWithMouse(window) else {
            scheduleCancellableCompleteRefreshSession(.ax(notif))
            return
        }
        if SeamController.shared.drag != nil { return } // Our own relayout under the seam drag's held button
        if try await isOwnFrameEcho(window) { return }
        resizeWithMouseTask?.cancel()
        resizeWithMouseTask = Task.startUnstructured {
            try checkCancellation()
            try await runLightSession(.ax(notif), token) {
                try await resizeWithMouse(window)
            }
        }
    }
}

@MainActor
func resetManipulatedWithMouseIfPossible() async throws {
    if clearManipulatedWithMouse() {
        scheduleCancellableCompleteRefreshSession(.resetManipulatedWithMouse, optimisticallyPreLayoutWorkspaces: true)
    }
}

/// Forgets the window the mouse was resizing. True when there was one, and the caller then owes a refresh
@MainActor
@discardableResult
func clearManipulatedWithMouse() -> Bool {
    guard currentlyManipulatedWithMouseWindowId != nil else { return false }
    currentlyManipulatedWithMouseWindowId = nil
    for workspace in Workspace.all {
        workspace.resetResizeWeightBeforeResizeRecursive()
    }
    return true
}

private let adaptiveWeightBeforeResizeWithMouseKey = TreeNodeUserDataKey<CGFloat>(key: "adaptiveWeightBeforeResizeWithMouseKey")

@MainActor
func resizeWithMouse(_ window: Window) async throws {
    resetClosedWindowsCache()
    switch window.windowParentCases {
        case .unbound: return
        case .desktop:
            window.placeFloat(at: try await window.getAxRect(.cancellable))
            currentlyManipulatedWithMouseWindowId = window.windowId
        case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer,
             .macosPopupWindowsContainer, .macosHiddenAppsWindowsContainer:
            return // Nothing to do for unconventional windows
        case .tilingContainer(let group) where group.isFloatingGroup:
            // A floating group resizes as one unit: the strip stays on top of its active tab
            guard let rect = try await window.getAxRect(.cancellable) else { return }
            group.placeFloat(at: TabGeometry.groupRect(content: rect))
            currentlyManipulatedWithMouseWindowId = window.windowId
        case .tilingContainer:
            guard let rect = try await window.getAxRect(.cancellable) else { return }
            guard let lastAppliedLayoutRect = window.lastAppliedLayoutPhysicalRect else {
                dockLog.notice("resize bail \(window.windowId): no lastApplied")
                return
            }
            let (lParent, lOwnIndex) = window.closestParent(hasChildrenInDirection: .left, withLayout: .tiles) ?? (nil, nil)
            let (dParent, dOwnIndex) = window.closestParent(hasChildrenInDirection: .down, withLayout: .tiles) ?? (nil, nil)
            let (uParent, uOwnIndex) = window.closestParent(hasChildrenInDirection: .up, withLayout: .tiles) ?? (nil, nil)
            let (rParent, rOwnIndex) = window.closestParent(hasChildrenInDirection: .right, withLayout: .tiles) ?? (nil, nil)
            // Only the adjacent sibling gives or takes the space, like a seam drag on that side (plan §4.3). No sibling
            // (the screen edge): nothing changes and mouse-up snaps the window back
            let table: [(CardinalDirection, CGFloat, TilingContainer?, Int?)] = [
                (.left, lastAppliedLayoutRect.minX - rect.minX, lParent, lOwnIndex.map { $0 - 1 }),
                (.down, rect.maxY - lastAppliedLayoutRect.maxY, dParent, dOwnIndex.map { $0 + 1 }),
                (.up, lastAppliedLayoutRect.minY - rect.minY, uParent, uOwnIndex.map { $0 - 1 }),
                (.right, rect.maxX - lastAppliedLayoutRect.maxX, rParent, rOwnIndex.map { $0 + 1 }),
            ]
            for (side, rawDiff, parent, siblingIndex) in table {
                // 5 pixels should be enough to fight with accumulated floating precision error
                guard let parent, let siblingIndex, parent.children.indices.contains(siblingIndex), abs(rawDiff) > 5 else { continue }
                let orientation = parent.orientation
                let chain = window.parentsWithSelf
                    .prefix(while: { $0 != parent })
                    .filter {
                        let p = $0.parent as? TilingContainer
                        return p?.orientation == orientation && p?.layout == .tiles
                    }
                let sibling = parent.children[siblingIndex]
                let siblingBefore = sibling.getWeightBeforeResize(orientation)
                let siblingFloor = min(SeamDrag.minLength, siblingBefore)
                let maxGrow = max(0, siblingBefore - siblingFloor)
                let maxShrink = chain.map { node in
                    let before = node.getWeightBeforeResize(orientation)
                    return max(0, before - min(SeamDrag.minLength, before))
                }.min() ?? 0
                let diff = min(max(rawDiff, -maxShrink), maxGrow)
                chain.forEach { $0.setWeight(orientation, $0.getWeightBeforeResize(orientation) + diff) }
                sibling.setWeight(orientation, siblingBefore - diff)
                dockLog.notice("resize \(window.windowId): \(side.rawValue, privacy: .public) edge \(Int(diff)) pt, adjacent sibling gives it")
            }
            currentlyManipulatedWithMouseWindowId = window.windowId
    }
}

extension TreeNode {
    @MainActor
    fileprivate func getWeightBeforeResize(_ orientation: Orientation) -> CGFloat {
        let currentWeight = getWeight(orientation) // Check assertions
        return getUserData(key: adaptiveWeightBeforeResizeWithMouseKey)
            ?? (lastAppliedLayoutVirtualRect?.getDimension(orientation) ?? currentWeight)
            .also { putUserData(key: adaptiveWeightBeforeResizeWithMouseKey, data: $0) }
    }

    fileprivate func resetResizeWeightBeforeResizeRecursive() {
        cleanUserData(key: adaptiveWeightBeforeResizeWithMouseKey)
        for child in children {
            child.resetResizeWeightBeforeResizeRecursive()
        }
    }
}
