@MainActor
func normalizeLayoutReason() async throws {
    for workspace in Workspace.all {
        let windows: [Window] = workspace.allLeafWindowsRecursive
        try await _normalizeLayoutReason(workspace: workspace, windows: windows)
    }
    try await _normalizeLayoutReason(workspace: focus.workspace, windows: macosMinimizedWindowsContainer.children.filterIsInstance(of: Window.self))
    try await validateStillPopups()
}

@MainActor
private func validateStillPopups() async throws {
    for node in macosPopupWindowsContainer.children {
        let popup = (node as! MacWindow)
        if popup.isDontArrange { continue } // A real window, kept out of the layout on purpose
        let windowLevel = getWindowLevel(for: popup.windowId)
        if try await popup.isWindowHeuristic(windowLevel, .cancellable) {
            try await popup.relayoutWindow(on: focus.workspace, .cancellable)
            await tryOnWindowDetected(popup)
        }
    }
}

@MainActor
private func _normalizeLayoutReason(workspace: Workspace, windows: [Window]) async throws {
    for window in windows {
        let isMacosFullscreen = try await window.isMacosFullscreen(.cancellable)
        let isMacosMinimized = try await (!isMacosFullscreen).andAsync { @MainActor @Sendable in try await window.isMacosMinimized(.cancellable) }
        let isMacosWindowOfHiddenApp = !isMacosFullscreen && !isMacosMinimized &&
            !config.automaticallyUnhideMacosHiddenApps && window.macAppUnsafe.nsApp.isHidden
        switch window.layoutReason {
            case .standard:
                guard window.parent != nil else { continue }
                switch true {
                    case isMacosFullscreen:
                        await window.leaveLayout(to: workspace.macOsNativeFullscreenWindowsContainer)
                    case isMacosMinimized:
                        await window.leaveLayout(to: macosMinimizedWindowsContainer)
                    case isMacosWindowOfHiddenApp:
                        await window.leaveLayout(to: workspace.macOsNativeHiddenAppsWindowsContainer)
                    default: break
                }
            case .macos(let prevParentKind, let slot):
                if !isMacosFullscreen && !isMacosMinimized && !isMacosWindowOfHiddenApp {
                    try await exitMacOsNativeUnconventionalState(window: window, prevParentKind: prevParentKind, slot: slot, workspace: workspace, .cancellable)
                }
        }
    }
}

extension Window {
    /// Minimize, macOS full screen, hidden app: remembers the slot (plan §7), then leaves the layout so the
    /// neighbours take the space
    @MainActor
    func leaveLayout(to container: NonLeafTreeNodeObject) async {
        guard let parent else { return }
        let slot = await RestoreSlot.of(self, macosFullscreen: container is MacosFullscreenWindowsContainer)
        // The AX read may suspend: the window may have moved meanwhile
        guard self.parent === parent else { return }
        layoutReason = .macos(prevParentKind: parent.kind, slot: slot)
        bind(to: container, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
    }
}

@MainActor
func exitMacOsNativeUnconventionalState(
    window: Window,
    prevParentKind: NonLeafTreeNodeKind,
    slot: RestoreSlot?,
    workspace: Workspace,
    _ cm: CancellationMode,
) async throws {
    window.layoutReason = .standard
    switch prevParentKind {
        case .desktop, .tilingContainer:
            if let slot {
                window.restore(to: slot, fallback: workspace)
            } else {
                window.bindAsFloat(to: workspace, at: nil)
            }
        case .workspace:
            break // Not possible
        case .macosPopupWindowsContainer: // Since the window was minimized/fullscreened it was mistakenly detected as popup. Relayout the window
            try await window.relayoutWindow(on: workspace, cm)
        case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer, .macosHiddenAppsWindowsContainer: // wtf case, should never be possible. But If encounter it, let's just re-layout window
            try await window.relayoutWindow(on: workspace, cm)
    }
}
