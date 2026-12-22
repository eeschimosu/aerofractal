import AppKit
import Common

/// What moves while a window is dragged: the stage's interactive mode (plan §5.2). Fakeable
@MainActor
protocol DockMotion: AnyObject {
    /// False: no stage, the drag runs without pictures
    func begin(_ workspace: Workspace) async -> Bool
    /// `targets` empty: only the preview and the thumbnail move
    func retarget(_ targets: [UInt32: Rect], preview: Rect?, thumbnail: StageThumbnail?)
    /// Commit: the tree already holds the drop, the stage hands over to the real layout. Otherwise it springs back
    func end(commit: Bool)
}

@MainActor
final class StageDockMotion: DockMotion {
    func begin(_ workspace: Workspace) async -> Bool { await StageController.shared.beginInteractive(workspace) }

    func retarget(_ targets: [UInt32: Rect], preview: Rect?, thumbnail: StageThumbnail?) {
        StageController.shared.retarget(targets, preview: preview, thumbnail: thumbnail)
    }

    func end(commit: Bool) { StageController.shared.endInteractive(commit: commit) }
}

/// Plan §3.2 as a `DockSink`: while hovering, the neighbours move to the layout the drop leads to (`DropPlanner`), the
/// dragged window is a thumbnail under the pointer and its after-rect is the frosted preview. Leaving every zone
/// springs the neighbours back. At drop the drop ops (the sink before this one) have changed the tree, and the stage
/// hands over to the real layout in one transition.
///
/// A float that moves on the Desktop is just being moved: the stage starts at its first dock zone
@MainActor
final class DockPreview: DockSink {
    private enum Mode: Equatable {
        /// `begin` is pending; `ended` holds the commit of a drop that came first
        case starting(ended: Bool?)
        case stage
    }

    private struct Drag {
        let id: Int
        let windowId: UInt32
        let workspace: Workspace
        let grab: CGPoint
        /// The window's frame at mouse-down: the thumbnail scales from it
        let origin: Rect?
        var mode: Mode?
        /// Last sent to the stage, the dragged window left out
        var targets: [UInt32: Rect] = [:]
        var preview: Rect?
        var pointer: CGPoint
    }

    private let motion: any DockMotion
    private let mouseDown: @MainActor () -> MouseDown?
    private var drag: Drag?
    private var nextId = 0
    /// Awaited by tests
    private(set) var starting: Task<Void, Never>?

    init(motion: any DockMotion = StageDockMotion(), mouseDown: @escaping @MainActor () -> MouseDown? = { MouseDownTracker.shared.last }) {
        self.motion = motion
        self.mouseDown = mouseDown
    }

    func dragUpdated(_ update: DragUpdate) {
        guard let window = Window.get(byId: update.draggedWindowId) else { return }
        if drag?.windowId != update.draggedWindowId {
            let down = mouseDown().flatMap { $0.windowId == update.draggedWindowId ? $0 : nil }
            nextId += 1
            drag = Drag(id: nextId, windowId: update.draggedWindowId, workspace: update.point.monitorApproximation.activeWorkspace, grab: down?.point ?? update.point, origin: down?.windowFrame, pointer: update.point)
        }
        guard var drag else { return }
        let zone = update.zone.forDragged(isFloat: window.isFloatingSubject)
        drag.pointer = update.point
        // The pictures live on the display the drag started on; elsewhere they stay as they were
        let onStage = update.point.monitorApproximation.activeWorkspace === drag.workspace
        let after = layout(of: drag.workspace, dragged: drag.windowId, zone: onStage ? zone : .none, at: update.point)
        let targets = after.filter { $0.key != drag.windowId }
        let preview = onStage && zone != .none ? previewRect(after[drag.windowId], zone: zone, window: window) : nil
        let changed = targets != drag.targets
        drag.targets = targets
        drag.preview = preview
        if drag.mode == nil, !(window.isFloatingSubject && zone == .float) {
            drag.mode = .starting(ended: nil)
            start(drag)
        }
        self.drag = drag
        if drag.mode == .stage {
            motion.retarget(changed ? targets : [:], preview: preview, thumbnail: thumbnail(drag))
        }
    }

    func dragEnded(_ intent: DropIntent) {
        guard var drag, drag.windowId == intent.draggedWindowId else { return }
        let commit = intent.zone.forDragged(isFloat: Window.get(byId: intent.draggedWindowId)?.isFloatingSubject == true) != .none
        switch drag.mode {
            case .stage:
                motion.end(commit: commit)
                self.drag = nil
            case .starting:
                drag.mode = .starting(ended: commit)
                self.drag = drag
            case nil:
                self.drag = nil
        }
    }

    private func start(_ drag: Drag) {
        let id = drag.id
        starting = Task.startUnstructured { @MainActor [weak self, motion] in
            let isOnStage = await motion.begin(drag.workspace)
            guard let self, var current = self.drag, current.id == id, case .starting(let ended) = current.mode else { return }
            if !isOnStage {
                self.drag = nil
                return
            }
            current.mode = .stage
            motion.retarget(current.targets, preview: current.preview, thumbnail: thumbnail(current))
            if let ended {
                motion.end(commit: ended)
                self.drag = nil
            } else {
                self.drag = current
            }
        }
    }

    /// The frosted after-rect: the dragged window's, or its whole group's when it lands in one. A tab drop frosts the
    /// target's place, strip included, as the two merge (film 0:14.75, 0:17.5)
    private func previewRect(_ rect: Rect?, zone: DropZone, window: Window) -> Rect? {
        guard let rect else { return nil }
        if case .tab = zone { return TabGeometry.groupRect(content: rect) }
        return window.tabGroup != nil ? TabGeometry.groupRect(content: rect) : rect
    }

    private func thumbnail(_ drag: Drag) -> StageThumbnail {
        StageThumbnail(windowId: drag.windowId, grab: drag.grab, pointer: drag.pointer, origin: drag.origin)
    }

    /// Every window's rect in the layout `zone` leads to, as the camera shows it
    private func layout(of workspace: Workspace, dragged: UInt32, zone: DropZone, at point: CGPoint) -> [UInt32: Rect] {
        let plan = DropPlanner.plan(
            FrozenTreeNode(workspace.rootTilingContainer),
            camera: workspace.cameraRoot.map(DropPlanner.NodeRef.init),
            layoutSize: workspace.layoutRect.size,
            dragged: dragged,
            zone: zone,
            floatFrame: dropFrame(of: dragged, at: point, down: mouseDown()),
            normalization: .current,
            floatArea: workspace.floatArea(of:),
        )
        return workspace.geometry(of: plan.camera).windowFrames
    }
}
