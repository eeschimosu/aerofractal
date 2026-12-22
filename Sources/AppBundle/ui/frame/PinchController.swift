import AppKit
import Common

/// Pinch and two-finger pan move the camera (docs.md:65, film 1:59-2:04). A pinch is taken on bare Desktop, or
/// anywhere with ⌥ held; a pan only on bare Desktop. While the fingers move, the whole layout scales or slides as one
/// picture on the stage; on release the camera settles on the node that fits the screen best and re-lays out there
@MainActor
final class PinchController {
    static let shared = PinchController()
    /// No gesture event for this long: the end event was lost, settle anyway
    static let watchdog: Duration = .milliseconds(300)

    enum Kind { case pinch, pan }

    private struct Session {
        let kind: Kind
        let workspace: Workspace
        var camera: CGRect
    }

    /// No managed window under the pointer, on the Desktop's own surface (the double-click hit test)
    var isBareDesktop: @MainActor (CGPoint) -> Bool = { DoubleClickMonitor.shared.target(at: $0) == .desktop }
    private var session: Session?
    private var stageRefused = false
    /// Monotonic counter so a late `beginInteractive` completion from a prior gesture cannot taint a new one
    private var gestureGeneration: UInt64 = 0
    /// Bumped by every gesture event: only the newest event's watchdog may settle
    private var lastEvent = 0
    var relayout: @MainActor () -> Void = { scheduleCancellableCompleteRefreshSession(.globalObserver("pinch")) }

    var isActive: Bool { session != nil }

    private init() {}

    func register(_ tap: EventTap) {
        tap.add(matching: [.gesture, .magnify, .scrollWheel]) { [weak self] event in
            self?.handle(event) ?? .pass
        }
        tap.onInterrupt { [weak self] in self?.cancel() }
    }

    private func handle(_ event: CGEvent) -> EventTap.Disposition {
        guard let ns = NSEvent(cgEvent: event) else { return .pass }
        switch ns.type {
            case .magnify: return magnify(ns, at: event.location, alt: event.flags.contains(.maskAlternate))
            case .scrollWheel: return scroll(ns, event)
            default: return .pass
        }
    }

    private func magnify(_ ns: NSEvent, at point: CGPoint, alt: Bool) -> EventTap.Disposition {
        if let session {
            guard session.kind == .pinch else { return .pass }
            switch ns.phase {
                case .ended, .cancelled: settle()
                default: move { RectCamera.scaled($0, by: ns.magnification, around: RectCamera.anchor(point, in: session.workspace.layoutRect)) }
            }
            return .consume
        }
        guard ns.phase == .began || ns.phase == .changed, alt || isBareDesktop(point), let workspace = start(.pinch, at: point) else { return .pass }
        move { RectCamera.scaled($0, by: ns.magnification, around: RectCamera.anchor(point, in: workspace.layoutRect)) }
        return .consume
    }

    /// Trackpad scrolls only (continuous, with phases); a wheel's notches pass. Momentum after the fingers lift passes
    private func scroll(_ ns: NSEvent, _ event: CGEvent) -> EventTap.Disposition {
        guard ns.momentumPhase.isEmpty, event.getIntegerValueField(.scrollWheelEventIsContinuous) == 1 else { return .pass }
        if let session {
            guard session.kind == .pan else { return .pass }
            switch ns.phase {
                case .ended, .cancelled: settle()
                default: move { RectCamera.panned($0, by: CGPoint(x: ns.scrollingDeltaX, y: ns.scrollingDeltaY), screen: session.workspace.layoutRect.size) }
            }
            return .consume
        }
        let point = event.location
        guard ns.phase == .began, isBareDesktop(point), start(.pan, at: point) != nil else { return .pass }
        return .consume
    }

    /// The pictures go up at the first event; until they are ready the newest targets are kept (`retarget`)
    func start(_ kind: Kind, at point: CGPoint) -> Workspace? {
        guard TrayMenuModel.shared.isEnabled, !StageController.shared.isAnimating else { return nil }
        let workspace = point.monitorApproximation.activeWorkspace
        session = Session(kind: kind, workspace: workspace, camera: workspace.cameraFraction)
        stageRefused = false
        gestureGeneration &+= 1
        let generation = gestureGeneration
        Task.startUnstructured { @MainActor [weak self] in
            let shown = await StageController.shared.beginInteractive(workspace)
            guard let self, self.gestureGeneration == generation, self.session != nil else { return }
            if !shown { self.stageRefused = true }
        }
        armWatchdog()
        return workspace
    }

    /// A lost end event must not leave the stage interactive (every layout skipped) or a pan eating every scroll
    private func armWatchdog() {
        lastEvent += 1
        let event = lastEvent
        Task.startUnstructured { @MainActor [weak self] in
            try? await Task.sleep(for: Self.watchdog)
            guard let self, self.lastEvent == event, self.session != nil else { return }
            self.settle()
        }
    }

    /// The tap went away mid-gesture: the pictures spring back, the camera stays
    func cancel() {
        guard session != nil else { return }
        session = nil
        lastEvent += 1
        if !stageRefused { StageController.shared.endInteractive(commit: false) }
    }

    private func move(_ change: (CGRect) -> CGRect) {
        guard var session else { return }
        armWatchdog()
        session.camera = change(session.camera)
        self.session = session
        StageController.shared.follow(session.workspace.rectCameraTargets(session.camera))
    }

    /// Film 2:01: the view settles on the space that fits best and re-lays out to fit, in one stage motion
    private func settle() {
        guard let session else { return }
        self.session = nil
        lastEvent += 1
        let workspace = session.workspace
        let node = workspace.bestFit(for: session.camera)
        _ = workspace.changeCameraWithHistory {
            workspace.setCamera(node)
            return true
        }
        workspace.focusInsideCamera()
        if stageRefused {
            relayout()
        } else {
            StageController.shared.endInteractive(commit: true)
        }
    }
}
