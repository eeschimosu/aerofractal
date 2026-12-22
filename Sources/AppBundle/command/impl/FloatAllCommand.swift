import AppKit
import Common

struct FloatAllCommand: Command {
    let args: FloatAllCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        for workspace in Workspace.all { workspace.floatAll() }
        return .succ
    }
}

extension Workspace {
    /// Every docked window becomes a float at its docked rect in the whole layout, the tree becomes `root[Desktop]` and
    /// the camera resets (plan §2.6). Windows that were on screen keep their last applied rect, so the stage animates
    /// them from where they stand
    @MainActor func floatAll() {
        let docked = rootTilingContainer.dockedWindowsRecursive
        let desktopIsAlone = existingDesktop.map { $0.parent === rootTilingContainer && rootTilingContainer.children.count == 1 } ?? false
        if docked.isEmpty && desktopIsAlone && cameraRoot == nil && cameraRect == nil { return }
        let canvas = canvasGeometry
        let parked = windowsToPark.toSet()
        let lastApplied = docked.map { (physical: $0.lastAppliedLayoutPhysicalRect, virtual: $0.lastAppliedLayoutVirtualRect) }

        let root = rootTilingContainer
        let desktop = desktop
        desktop.bind(to: root, adaptiveWeight: 1, index: 0)
        for child in root.children where child !== desktop { child.unbindFromParent() }
        _ = changeCameraWithHistory {
            setCamera(nil)
            return true
        }
        for (window, applied) in zip(docked, lastApplied) {
            window.bindAsFloat(to: self, at: canvas.frame(of: window)?.physical)
            let onScreen = !parked.contains(window)
            window.lastAppliedLayoutPhysicalRect = onScreen ? applied.physical : nil
            window.lastAppliedLayoutVirtualRect = onScreen ? applied.virtual : nil
        }
    }
}
