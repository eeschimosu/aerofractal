import AppKit
import Common

/// The green button toggles dock and float (docs.md:51): a docked window floats at its rect, a float docks at the
/// screen edge nearest its centre. A tab acts for its whole group (`Window.dragSubject`), which floats or docks as
/// one node. ⌥-click is the native zoom; windows of don't-arrange apps keep theirs
enum GreenButtonPlan {
    /// Nil: the window is neither docked nor a float on a shown Desktop
    @MainActor static func zone(for window: Window, in workspace: Workspace) -> (zone: DropZone, floatFrame: Rect?)? {
        guard let rect = window.lastAppliedLayoutPhysicalRect else { return nil }
        switch window.windowParentCases {
            case .tilingContainer, .desktop: break
            case .macosFullscreenWindowsContainer, .macosMinimizedWindowsContainer, .macosPopupWindowsContainer,
                 .macosHiddenAppsWindowsContainer, .unbound:
                return nil
        }
        if window.isFloatingSubject {
            let subjectRect = window.dragSubject === window ? rect : TabGeometry.groupRect(content: rect)
            return (.dockRoot(side: nearestEdge(of: subjectRect.center, in: workspace.workspaceMonitor.visibleRect)), nil)
        }
        guard let desktop = workspace.existingDesktop, !desktop.isHidden else { return nil }
        return (.float, rect)
    }

    static func nearestEdge(of point: CGPoint, in screen: Rect) -> CardinalDirection {
        let distances: [(CardinalDirection, CGFloat)] = [
            (.left, point.x - screen.minX), (.right, screen.maxX - point.x), (.up, point.y - screen.minY), (.down, screen.maxY - point.y),
        ]
        return distances.min { $0.1 < $1.1 }.orDie().0
    }
}

/// The tap decides at mouse-down, so the button's frame must already be known: it is read through AX when the
/// pointer enters a managed window's title strip and kept for `cacheLifetime`
@MainActor
final class GreenButtonController {
    static let shared = GreenButtonController()
    static let cacheLifetime: Duration = .seconds(1)
    static let pointerInterval: Duration = .milliseconds(100)

    private struct Cached {
        /// The window's rect when the button was read: a window that moved since has a stale button
        let windowRect: Rect
        let button: Rect?
        let at: ContinuousClock.Instant
    }

    var readButton: @MainActor (Window) async -> Rect? = { window in
        guard let window = window as? MacWindow else { return nil }
        return try? await window.macApp.getAxZoomButtonRect(window.windowId, .cancellable)
    }
    var now: @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }
    var relayout: @MainActor () -> Void = {
        scheduleCancellableCompleteRefreshSession(.globalObserver("greenButton"), optimisticallyPreLayoutWorkspaces: true)
    }
    private var cache: [UInt32: Cached] = [:]
    private var reading: Set<UInt32> = []
    /// The mouse-up of a consumed click must not reach the app either. Cleared by the next press, if that up was lost
    var swallowUp = false
    private var monitor: Any?
    private var lastPointerCheck: ContinuousClock.Instant?

    private init() {}

    func register(_ tap: EventTap) {
        tap.add(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            self?.handle(event) ?? .pass
        }
        tap.onInterrupt { [weak self] in self?.swallowUp = false }
    }

    /// The pointer feeds the button cache through a passive monitor, never through the tap
    func startPointerMonitor() {
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
                let point = mouseLocation
                Task.startUnstructured { @MainActor in GreenButtonController.shared.pointerMoved(to: point) }
            }
        }
    }

    /// Managed windows on the pointer's display whose title strip holds the point
    private func titleStripWindows(at point: CGPoint) -> [Window] {
        let workspace = point.monitorApproximation.activeWorkspace
        let parked = workspace.windowsToPark.toSet()
        return (workspace.rootTilingContainer.dockedWindowsRecursive + workspace.floats).filter { window in
            guard !parked.contains(window), let rect = window.lastAppliedLayoutPhysicalRect else { return false }
            return rect.contains(point) && point.y - rect.minY < DoubleClickMonitor.titleBarHeight
        }
    }

    func pointerMoved(to point: CGPoint) {
        guard config.gestures.enabled, TrayMenuModel.shared.isEnabled else { return }
        let now = now()
        if let lastPointerCheck, now - lastPointerCheck < Self.pointerInterval { return }
        lastPointerCheck = now
        for window in titleStripWindows(at: point) where !reading.contains(window.windowId) {
            if let cached = cache[window.windowId], now - cached.at < Self.cacheLifetime, cached.windowRect == window.lastAppliedLayoutPhysicalRect { continue }
            read(window)
        }
    }

    private func read(_ window: Window) {
        guard let windowRect = window.lastAppliedLayoutPhysicalRect else { return }
        let windowId = window.windowId
        reading.insert(windowId)
        Task.startUnstructured { @MainActor in
            let button = await self.readButton(window)
            self.reading.remove(windowId)
            self.cache[windowId] = Cached(windowRect: windowRect, button: button, at: self.now())
        }
    }

    /// The window whose cached green button holds the point, if that window is the topmost one there
    func target(at point: CGPoint, windowUnder: (CGPoint) -> UInt32?) -> Window? {
        let now = now()
        let hits = cache.filter { id, cached in
            cached.button?.contains(point) == true && now - cached.at < Self.cacheLifetime &&
                Window.get(byId: id)?.lastAppliedLayoutPhysicalRect == cached.windowRect
        }
        guard !hits.isEmpty, let top = windowUnder(point), hits[top] != nil, let window = Window.get(byId: top) else { return nil }
        if let bundleId = window.app.rawAppBundleId, StateStore.shared.state.dontArrange.contains(bundleId) { return nil }
        return window
    }

    private func handle(_ event: CGEvent) -> EventTap.Disposition {
        switch event.type {
            case .leftMouseDown:
                guard !event.flags.contains(.maskAlternate), TrayMenuModel.shared.isEnabled, !StageController.shared.isAnimating else { return .pass }
                let point = event.location
                guard let window = target(at: point, windowUnder: { MouseDownTracker.shared.windowUnder($0)?.windowId }),
                      let workspace = window.nodeWorkspace, toggle(window, in: workspace)
                else { return .pass }
                swallowUp = true
                return .consume
            case .leftMouseUp:
                guard swallowUp else { return .pass }
                swallowUp = false
                return .consume
            default:
                return .pass
        }
    }

    /// Through the stage, like a drop: the drop op changes the tree, the next layout animates it
    @discardableResult
    func toggle(_ window: Window, in workspace: Workspace) -> Bool {
        guard let plan = GreenButtonPlan.zone(for: window, in: workspace) else { return false }
        applyDrop(plan.zone, window: window, workspace: workspace, floatFrame: plan.floatFrame)
        cache[window.windowId] = nil
        relayout()
        return true
    }
}

/// Registers the gesture handlers on the tap once; `gestures.enabled` then only installs or removes the tap
@MainActor
enum GestureControllers {
    private static var started = false

    static func startOnce(_ tap: EventTap = .shared) {
        if started { return }
        started = true
        register(tap)
        GreenButtonController.shared.startPointerMonitor()
    }

    static func register(_ tap: EventTap) {
        // Every press first: a session that lost its mouse-up must not take this click's drags or up
        tap.add(matching: [.leftMouseDown], consumes: false) { _ in
            FrameController.shared.reset()
            GreenButtonController.shared.swallowUp = false
            return .pass
        }
        // The rectangle before the button: ⌘⇧ on a green button frames, it doesn't toggle
        FrameController.shared.register(tap)
        GreenButtonController.shared.register(tap)
        PinchController.shared.register(tap)
    }
}
