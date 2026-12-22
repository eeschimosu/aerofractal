import AppKit
import Common
import os

let seamLog = Logger(subsystem: aeroSpaceAppId, category: "seam")

/// What moves while a seam is dragged: pictures on the stage's interactive mode with AX applied once at mouse-up
/// (plan §5.2, `StageSeamMotion`), or the real windows when there is no stage (`LiveRelayoutSeamMotion`)
@MainActor
protocol SeamMotion: AnyObject {
    func begin(_ workspace: Workspace, targets: [UInt32: Rect])
    func retarget(_ workspace: Workspace, targets: [UInt32: Rect])
    func end(_ workspace: Workspace, commit: Bool)
}

/// Re-lays out the real windows on every move; the expected-frame guard keeps their AX echo away from the mouse observers
@MainActor
final class LiveRelayoutSeamMotion: SeamMotion {
    func begin(_: Workspace, targets _: [UInt32: Rect]) {}
    func retarget(_: Workspace, targets _: [UInt32: Rect]) { relayout() }
    func end(_: Workspace, commit _: Bool) { relayout() }

    private func relayout() {
        scheduleCancellableCompleteRefreshSession(.resetManipulatedWithMouse, optimisticallyPreLayoutWorkspaces: true)
    }
}

/// The seam drag on the stage's interactive mode. `beginInteractive` is async and the drag is not: moves before the
/// pictures are up are dropped (the stage springs to the newest targets once they are), and a mouse-up before then is
/// kept and applied when `beginInteractive` returns. No stage: the drag runs on `fallback`
@MainActor
final class StageSeamMotion: SeamMotion {
    private enum Mode {
        case idle
        /// `beginInteractive` is pending; `ended` holds the commit of a mouse-up that came first
        case starting(ended: Bool?)
        case stage
        case live
    }

    private let fallback: any SeamMotion
    private var mode = Mode.idle
    /// Awaited by tests
    private(set) var starting: Task<Void, Never>?

    init(fallback: any SeamMotion = LiveRelayoutSeamMotion()) {
        self.fallback = fallback
    }

    func begin(_ workspace: Workspace, targets: [UInt32: Rect]) {
        mode = .starting(ended: nil)
        starting = Task.startUnstructured { @MainActor [weak self] in
            let isOnStage = await StageController.shared.beginInteractive(workspace)
            guard let self, case .starting(let ended) = mode else { return }
            let targets = workspace.layoutGeometry.windowFrames
            if isOnStage {
                mode = .stage
                StageController.shared.retarget(targets)
            } else {
                mode = .live
                fallback.begin(workspace, targets: targets)
            }
            if let ended { end(workspace, commit: ended) }
        }
    }

    func retarget(_ workspace: Workspace, targets: [UInt32: Rect]) {
        switch mode {
            case .stage: StageController.shared.retarget(targets)
            case .live: fallback.retarget(workspace, targets: targets)
            case .idle, .starting: break
        }
    }

    /// Commit: the weights already changed; `endInteractive` requests the refresh that hands over to the real layout
    func end(_ workspace: Workspace, commit: Bool) {
        switch mode {
            case .stage:
                mode = .idle
                StageController.shared.endInteractive(commit: commit)
            case .live:
                mode = .idle
                fallback.end(workspace, commit: commit)
            case .starting:
                mode = .starting(ended: commit)
            case .idle:
                break
        }
    }
}

/// One `SeamPanel` per seam of every visible workspace (plan §4.2). Rebuilt on every refresh, hidden while the stage
/// moves pictures, and the only thing that changes weights during a seam drag
@MainActor
final class SeamController {
    static let shared = SeamController()
    /// Thinner gaps can't be grabbed, so they get no panel
    static let minThickness: CGFloat = 2

    var motion: any SeamMotion = StageSeamMotion()
    private var panels: [SeamPanel] = []
    private(set) var drag: (seam: SeamDrag, workspace: Workspace, start: CGPoint)?

    private init() {}

    func refresh() {
        if drag != nil { return }
        guard TrayMenuModel.shared.isEnabled, config.dock.enabled, !isLayoutFrozen else {
            panels.forEach { $0.orderOut(nil) }
            return
        }
        let seams = monitors.flatMap { monitor in
            let workspace = monitor.activeWorkspace
            return workspace.seams.filter { min($0.rect.width, $0.rect.height) >= Self.minThickness }.map { ($0, workspace) }
        }
        while panels.count < seams.count { panels.append(SeamPanel()) }
        for (panel, (seam, workspace)) in zip(panels, seams) { panel.show(seam, in: workspace) }
        panels.dropFirst(seams.count).forEach { $0.orderOut(nil) }
        let keepCount = max(seams.count, 16)
        if panels.count > keepCount { panels.removeSubrange(keepCount...) }
    }

    /// Points are in the top-left-origin space of the seam rects
    func beginDrag(_ seam: Seam, in workspace: Workspace, at point: CGPoint) {
        guard seam.isLive else { return }
        panels.filter { $0.seam != seam }.forEach { $0.orderOut(nil) }
        let gap = CGFloat(ResolvedGaps(gaps: config.gaps, monitor: workspace.workspaceMonitor).inner.get(seam.orientation))
        drag = (SeamDrag(seam, innerGap: gap), workspace, point)
        seamLog.notice("seam begin \(seam.logDescription, privacy: .public)")
        motion.begin(workspace, targets: workspace.layoutGeometry.windowFrames)
    }

    /// The dragged seam's new rect, for its panel to follow
    @discardableResult
    func dragMoved(to point: CGPoint) -> Rect? {
        guard let (seamDrag, workspace, start) = drag else { return nil }
        seamDrag.apply(delta: point.getProjection(seamDrag.seam.orientation) - start.getProjection(seamDrag.seam.orientation))
        motion.retarget(workspace, targets: workspace.layoutGeometry.windowFrames)
        return workspace.seams.first { $0.before === seamDrag.seam.before && $0.after === seamDrag.seam.after }?.rect
    }

    /// The mouse-up lands on our own panel, never on the global mouse-up monitor, so the manipulated window is reset
    /// here. `motion.end` runs the refresh that follows
    func endDrag(at point: CGPoint) {
        guard let (seamDrag, workspace, start) = drag else { return }
        dragMoved(to: point)
        drag = nil
        let delta = point.getProjection(seamDrag.seam.orientation) - start.getProjection(seamDrag.seam.orientation)
        seamLog.notice("seam end \(seamDrag.seam.logDescription, privacy: .public): \(Int(delta)) pt")
        clearManipulatedWithMouse()
        motion.end(workspace, commit: true)
    }
}
