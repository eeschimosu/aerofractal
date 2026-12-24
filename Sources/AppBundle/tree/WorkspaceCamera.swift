import Common

extension Workspace {
    @MainActor var cameraNode: TreeNode { cameraRoot ?? rootTilingContainer }

    /// Off-camera windows, floats included (plan §2.1), the floats of a hidden Desktop, the tabs behind the active
    /// tab of every group the camera shows and collapsed windows (plan v0.5). Under a rect camera the windows laid out
    /// wholly off the screen; one partly on screen keeps its frame, which macOS accepts
    @MainActor var windowsToPark: [Window] {
        windowsToPark(using: nil)
    }

    @MainActor func windowsToPark(using precomputedGeometry: TreeGeometry?) -> [Window] {
        let hiddenFloats = children.lazy.compactMap { $0 as? Desktop }.first?.floatWindowsRecursive ?? []
        let behindTabs = cameraNode.parkedTabWindowsRecursive
        // Compute layout geometry once for both collapse evaluation and rect-camera off-screen filtering
        let geometry: TreeGeometry? = precomputedGeometry ?? ((cameraRect != nil || cameraNode is TilingContainer) ? layoutGeometry : nil)
        // A tab behind the active one inside a collapsed group is both a parked tab and a collapsed window
        let behindTabSet = behindTabs.toSet()
        let collapsed = geometry.map { collapsedWindows(using: $0) } ?? []
        let inCameraParked = behindTabs + collapsed.filter { !behindTabSet.contains($0) }
        if cameraRect != nil, let geometry {
            let screen = workspaceMonitor.visibleRect
            // Tabs behind the active one share its on-screen rect, so the off-screen test alone would unpark them
            let alreadyParked = inCameraParked.toSet()
            let offScreen = rootTilingContainer.allLeafWindowsRecursive.filter {
                !alreadyParked.contains($0) && geometry.frame(of: $0)?.physical.intersects(screen) != true
            }
            return offScreen + hiddenFloats + inCameraParked
        }
        guard let cameraRoot else { return hiddenFloats + inCameraParked }
        let inCamera = cameraRoot.allLeafWindowsRecursive.toSet()
        return rootTilingContainer.allLeafWindowsRecursive.filter { !inCamera.contains($0) } + hiddenFloats + inCameraParked
    }

    /// Always true without a camera
    @MainActor func isInCamera(_ node: TreeNode) -> Bool {
        guard let cameraRoot else { return true }
        return node.parentsWithSelf.contains { $0 === cameraRoot }
    }

    @MainActor func setCamera(_ node: TreeNode?) {
        cameraRect = nil
        cameraRoot = node === rootTilingContainer ? nil : node
    }

    /// To the selection when one is set. Otherwise one level down toward `window`, but never below the window's parent
    @MainActor func zoomIn(toward window: Window) -> Bool {
        widenCamera(toInclude: window)
        if let selection = effectiveSelection(focusedWindow: window) {
            self.selection = nil
            setCamera(selection)
            return true
        }
        let path = window.parentsWithSelf
        guard let cameraIndex = path.firstIndex(where: { $0 === cameraNode }), cameraIndex >= 2 else { return false }
        setCamera(path[cameraIndex - 1])
        return true
    }

    @MainActor func widenCamera(toInclude window: Window, uncollapse: Bool = true) {
        guard window.nodeWorkspace === self else { return }
        // Focusing a collapsed window from outside (e.g. Cmd-Tab or the Dock) must bring it on screen rather than
        // leaving it parked under an icon tile and swallowing keystrokes (v0.5 gap). Skipped during validateCamera
        // so zooming out past a collapsed window does not snap straight back into it.
        if uncollapse && collapsedWindows.contains(window) {
            let target: TreeNode = window.tabGroup ?? window
            if cameraNode !== target {
                _ = changeCameraWithHistory {
                    setCamera(target)
                    return true
                }
            }
            return
        }
        if let cameraRect {
            // A rect camera grows by the window's rect, only when the window is wholly off the screen
            guard windowsToPark.contains(window), let rect = fraction(of: window, in: canvasGeometry) else { return }
            setCamera(rect: cameraRect.union(rect))
            return
        }
        guard let cameraRoot else { return }
        let windowPath = window.parentsWithSelf
        let root = rootTilingContainer
        guard windowPath.contains(where: { $0 === root }) else { return }
        if windowPath.contains(where: { $0 === cameraRoot }) { return }
        setCamera(cameraRoot.parentsWithSelf.first { node in windowPath.contains { $0 === node } })
    }

    @MainActor func validateCamera() {
        if cameraRect != nil {
            let allWindows = rootTilingContainer.allLeafWindowsRecursive
            let parked = windowsToPark.toSet()
            if allWindows.isEmpty || !allWindows.contains(where: { !parked.contains($0) }) {
                self.cameraRect = nil
                return
            }
            let focus = focus
            if focus.workspace === self, let window = focus.windowOrNil {
                widenCamera(toInclude: window, uncollapse: false)
            }
            return
        }
        guard let cameraRoot else { return }
        let root = rootTilingContainer
        if !cameraRoot.parents.contains(where: { $0 === root }) {
            self.cameraRoot = nil
            return
        }
        let focus = focus
        if focus.workspace === self, let window = focus.windowOrNil {
            widenCamera(toInclude: window, uncollapse: false)
        }
    }
}
