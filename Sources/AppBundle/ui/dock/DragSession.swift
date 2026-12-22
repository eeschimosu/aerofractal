import AppKit
import Common

/// One window drag, from the first AX move under the left button to mouse-up (plan §4.1). Turns raw `DragEvent`s
/// into `DragUpdate`s and one `DropIntent` for the sink. Inert until a sink is attached: without one the old
/// swap-on-drag (`mouse/moveWithMouse.swift`) runs
@MainActor
final class DragSession {
    static let shared = DragSession(source: AxDragEventSource.shared, sceneAt: DragSession.liveScene)

    enum State: Equatable {
        case idle
        case dragging(windowId: UInt32)
    }

    var sink: (any DockSink)? {
        didSet {
            if sink == nil {
                source.stop()
                reset()
            } else if oldValue == nil {
                source.start { [weak self] in self?.handle($0) }
            }
        }
    }
    private(set) var state = State.idle

    private let source: any DragEventSource
    private let sceneAt: @MainActor (_ point: CGPoint, _ draggedWindowId: UInt32) -> DockScene?
    private let metrics: DockMetrics
    private let now: () -> ContinuousClock.Instant
    private let after: (Duration, @escaping @MainActor () -> Void) -> Void
    private var middle: (windowId: UInt32, since: ContinuousClock.Instant)?
    private var lastPoint = CGPoint.zero
    private var generation = 0

    init(
        source: any DragEventSource,
        sceneAt: @escaping @MainActor (_ point: CGPoint, _ draggedWindowId: UInt32) -> DockScene?,
        metrics: DockMetrics = .default,
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        after: @escaping (Duration, @escaping @MainActor () -> Void) -> Void = { delay, body in
            Task.startUnstructured { @MainActor in
                try? await Task.sleep(for: delay)
                body()
            }
        },
    ) {
        self.source = source
        self.sceneAt = sceneAt
        self.metrics = metrics
        self.now = now
        self.after = after
    }

    func handle(_ event: DragEvent) {
        switch (event, state) {
            case (.windowMoved(let id, let point), .idle):
                state = .dragging(windowId: id)
                sink?.dragUpdated(update(id, point))
            case (.windowMoved(let id, let point), .dragging(let dragged)) where id == dragged:
                sink?.dragUpdated(update(id, point))
            case (.pointerMoved(let point), .dragging(let id)):
                sink?.dragUpdated(update(id, point))
            case (.mouseUp(let point), .dragging(let id)):
                let intent = DropIntent(draggedWindowId: id, point: point, zone: update(id, point).zone)
                reset()
                sink?.dragEnded(intent)
            case (.windowMoved, .dragging), (.pointerMoved, .idle), (.mouseUp, .idle):
                break
        }
    }

    private func update(_ id: UInt32, _ point: CGPoint) -> DragUpdate {
        lastPoint = point
        guard let scene = sceneAt(point, id) else {
            middle = nil
            return DragUpdate(draggedWindowId: id, point: point, zone: .none)
        }
        let region = DropZoneResolver.region(at: point, in: scene, metrics: metrics)
        if case .windowMiddle(let target) = region {
            if middle?.windowId != target {
                middle = (target, now())
                scheduleDwellExpiry(id)
            }
        } else {
            middle = nil
        }
        let dwell = middle.map { now() - $0.since } ?? .zero
        return DragUpdate(draggedWindowId: id, point: point, zone: DropZoneResolver.zone(for: region, dwell: dwell, metrics: metrics))
    }

    /// The pointer may rest in the middle without further events; re-evaluate when the dwell elapses
    private func scheduleDwellExpiry(_ id: UInt32) {
        generation += 1
        let current = generation
        let target = middle?.windowId
        after(metrics.middleDwell) { [weak self] in
            guard let self, generation == current, state == .dragging(windowId: id), middle?.windowId == target else { return }
            sink?.dragUpdated(update(id, lastPoint))
        }
    }

    private func reset() {
        state = .idle
        middle = nil
        generation += 1
    }
}

extension DragSession {
    /// Docked windows and the Desktop of the active workspace on the monitor under the pointer, as laid out last, and
    /// the floats on that Desktop. A tab group is one tile under its active tab's id, like `findWindowRecursively`.
    /// The dragged window is left out, and so is its whole group: a group drags as a unit
    static func liveScene(_ point: CGPoint, _ draggedWindowId: UInt32) -> DockScene? {
        let monitor = point.monitorApproximation
        let workspace = monitor.activeWorkspace
        let dragged = Window.get(byId: draggedWindowId)?.dragSubject
        var tiles: [DockScene.Tile] = []
        var floats: [DockScene.Tile] = []
        var desktopRect: Rect? = nil
        // A window, or a group under its active tab's id, with its whole rect
        func tile(_ node: TreeNode) -> DockScene.Tile? {
            guard node !== dragged, let window = node.mostRecentWindowRecursive, let rect = node.lastAppliedLayoutPhysicalRect else { return nil }
            return DockScene.Tile(windowId: window.windowId, rect: rect)
        }
        func visit(_ node: TreeNode) {
            switch node.tilingTreeNodeCasesOrDie() {
                case .window(let window):
                    if !window.isFloating, let tile = tile(window) { tiles.append(tile) }
                case .tilingContainer(let container):
                    switch container.layout {
                        case .tiles: container.children.forEach(visit)
                        case .tabs: if let tile = tile(container) { tiles.append(tile) }
                    }
                case .desktop(let desktop):
                    desktopRect = desktop.lastAppliedLayoutPhysicalRect
                    floats = desktop.mruChildren.compactMap(tile)
            }
        }
        // Only the camera's subtree is laid out: off-camera rects are stale
        visit(workspace.cameraNode)
        return DockScene(monitorRect: monitor.visibleRect, tiles: tiles, desktopRect: desktopRect, floats: floats)
    }
}

/// Production events: `movedObs` reports AX moves of the window under the mouse, a global monitor reports
/// `leftMouseDragged` while a drag runs (AX moves stop when the window is clamped), `GlobalObserver` reports mouse-up
@MainActor
final class AxDragEventSource: DragEventSource {
    static let shared = AxDragEventSource()
    private var handler: (@MainActor (DragEvent) -> Void)?
    private var dragMonitor: Any?

    private init() {}

    func start(_ handler: @escaping @MainActor (DragEvent) -> Void) { self.handler = handler }

    func stop() {
        handler = nil
        removeDragMonitor()
    }

    func windowMoved(_ window: Window, at point: CGPoint) {
        // An AX notification that lands after mouse-up must not start a new drag
        guard let handler, isLeftMouseButtonDown else { return }
        switch window.windowParentCases {
            case .tilingContainer, .desktop: break
            case .macosFullscreenWindowsContainer, .macosMinimizedWindowsContainer, .macosPopupWindowsContainer,
                 .macosHiddenAppsWindowsContainer, .unbound: return
        }
        if dragMonitor == nil {
            dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { _ in
                Task.startUnstructured { @MainActor in AxDragEventSource.shared.handler?(.pointerMoved(mouseLocation)) }
            }
        }
        handler(.windowMoved(windowId: window.windowId, point: point))
    }

    func mouseUp(at point: CGPoint) {
        removeDragMonitor()
        handler?(.mouseUp(point))
    }

    private func removeDragMonitor() {
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
        dragMonitor = nil
    }
}
