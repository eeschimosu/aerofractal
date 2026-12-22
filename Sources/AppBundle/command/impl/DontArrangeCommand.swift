import AppKit
import Common

struct DontArrangeCommand: Command {
    let args: DontArrangeCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        guard let bundleId = args.appBundleId ?? target.windowOrNil?.app.rawAppBundleId else {
            return .fail(io.err("No app: pass --app <bundle-id> or focus a window"))
        }
        StateStore.shared.update { state in
            if args.off {
                state.dontArrange.remove(bundleId)
            } else {
                state.dontArrange.insert(bundleId)
            }
        }
        if args.off {
            for case let window as Window in macosPopupWindowsContainer.children where window.app.rawAppBundleId == bundleId {
                let workspace = window.lastAppliedLayoutPhysicalRect?.center.monitorApproximation.activeWorkspace ?? target.workspace
                window.bindAsFloat(to: workspace, at: nil)
            }
            return .succ
        }
        for workspace in Workspace.all {
            let parked = workspace.windowsToPark.toSet()
            let canvas = workspace.canvasGeometry
            for window in workspace.allLeafWindowsRecursive where window.app.rawAppBundleId == bundleId && (window.isFloating || window.parent is TilingContainer) {
                // A parked window's last applied rect is gone or off screen: it goes back to where the layout keeps it
                let isParked = parked.contains(window) || window.lastAppliedLayoutPhysicalRect == nil
                let floatRect = window.floatPlacement.flatMap { placement in
                    (window.parent as? Desktop)?.placementRect.map { placement.rect(in: $0, readBackSize: window.floatReadBackSize) }
                }
                let rect = isParked ? floatRect ?? canvas.frame(of: window)?.physical : window.lastAppliedLayoutPhysicalRect
                window.bind(to: macosPopupWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
                (window as? MacWindow)?.unhideFromCorner()
                if let rect { window.setAxFrame(rect.topLeftCorner, rect.size) }
            }
        }
        return .succ
    }
}

extension Window {
    /// Its app is on the don't-arrange list, so it stays out of the layout
    @MainActor var isDontArrange: Bool {
        app.rawAppBundleId.map { StateStore.shared.state.dontArrange.contains($0) } ?? false
    }
}
