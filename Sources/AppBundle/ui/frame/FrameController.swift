import AppKit
import Common

/// A space the ⌘⇧ rectangle can cover: a docked window or the Desktop, on screen now and in root-layout fractions
struct FrameSpace: Equatable {
    /// On screen now, global top-left points
    let rect: Rect
    /// In fractions of the root layout: what the camera frames
    let fraction: CGRect
    /// The Desktop with no float has nothing to focus
    let hasWindow: Bool
}

/// What a ⌘⇧ rectangle frames (docs.md:71, film 1:38): every space whose rect it covers by more than half
enum FrameSnap {
    struct Selection: Equatable {
        let spaces: [FrameSpace]
        /// The outline: the union of the spaces' screen rects
        let outline: Rect
        /// The camera on release: the union of their root-layout fractions
        let camera: CGRect
    }

    /// Nil: nothing is covered by more than half, or only spaces with nothing to focus
    static func select(_ drag: Rect, in spaces: [FrameSpace]) -> Selection? {
        var selected: [FrameSpace] = []
        for space in spaces where space.rect.width > 0 && space.rect.height > 0 {
            let overlap = drag.cgRect.intersection(space.rect.cgRect)
            if overlap.isNull || overlap.width * overlap.height <= space.rect.width * space.rect.height / 2 { continue }
            // Tabs of one group share a rect: they are one space
            if selected.contains(where: { $0.rect.isClose(to: space.rect, tolerance: 0.5) }) { continue }
            selected.append(space)
        }
        guard selected.contains(where: \.hasWindow), let first = selected.first else { return nil }
        let outline = selected.dropFirst().reduce(first.rect.cgRect) { $0.union($1.rect.cgRect) }
        let camera = selected.dropFirst().reduce(first.fraction) { $0.union($1.fraction) }
        return Selection(
            spaces: selected,
            outline: Rect(topLeftX: outline.minX, topLeftY: outline.minY, width: outline.width, height: outline.height),
            camera: camera,
        )
    }

    static func hint(_ selection: Selection?) -> String {
        guard let selection else { return "Esc to cancel" }
        let count = selection.spaces.count
        return "Release to focus \(count) space\(count == 1 ? "" : "s") · Esc to cancel"
    }
}

extension Workspace {
    /// The spaces on screen under the current camera: docked windows and the shown Desktop
    @MainActor var frameSpaces: [FrameSpace] {
        let layout = layoutGeometry
        let canvas = canvasGeometry
        var result: [FrameSpace] = []
        func add(_ node: TreeNode, hasWindow: Bool) {
            guard let rect = layout.frame(of: node)?.physical, let fraction = fraction(of: node, in: canvas) else { return }
            result.append(FrameSpace(rect: rect, fraction: fraction, hasWindow: hasWindow))
        }
        func visit(_ node: TreeNode) {
            switch node.tilingTreeNodeCasesOrDie() {
                case .tilingContainer(let container): container.children.forEach(visit)
                case .desktop(let desktop): add(desktop, hasWindow: !desktop.floats.isEmpty)
                case .window(let window): add(window, hasWindow: true)
            }
        }
        visit(cameraNode)
        return result
    }
}

/// ⌘⇧-drag a rectangle (docs.md:71): the tap consumes the drag, the outline snaps to the spaces it covers, Esc
/// (the `frame` mode binds it to `mode main`) cancels, release frames them with the rect camera
@MainActor
final class FrameController {
    static let shared = FrameController()
    static let modeId = "frame"

    /// A ⌘⇧-click that moves less than this is the app's click, replayed at mouse-up
    static let clickSlop: CGFloat = 4

    private struct Session {
        let workspace: Workspace
        let origin: CGPoint
        /// Copy of the consumed mouse-down, for the replay
        let down: CGEvent?
        var dragged = false
        var selection: FrameSnap.Selection?
        var cancelled = false
        /// The mode switch is async: only leaving `frame` after entering it is an Esc
        var enteredMode = false

        @MainActor mutating func isCancelled() -> Bool {
            if activeMode == FrameController.modeId { enteredMode = true }
            return cancelled || (enteredMode && activeMode != FrameController.modeId)
        }
    }

    private var session: Session?
    private lazy var panel = FrameOutlinePanel()
    var switchMode: @MainActor (String) async -> Void = { await activateMode_nonCancellable($0) }
    var isArmed: Bool { session != nil }
    private var escWatch: Task<Void, Never>?

    private init() {}

    func register(_ tap: EventTap) {
        tap.add(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.handle(event) ?? .pass
        }
        tap.onInterrupt { [weak self] in self?.reset() }
    }

    /// A session whose mouse-up was lost: drop it and leave the `frame` mode, so hotkeys work again
    func reset() {
        guard session != nil else { return }
        end()
        restoreMainMode()
    }

    private func handle(_ event: CGEvent) -> EventTap.Disposition {
        let point = event.location
        switch event.type {
            case .leftMouseDown:
                // A new press means any earlier session lost its mouse-up
                reset()
                let flags = event.flags
                guard flags.contains(.maskCommand), flags.contains(.maskShift), !flags.contains(.maskAlternate), !flags.contains(.maskControl),
                      TrayMenuModel.shared.isEnabled, !StageController.shared.isAnimating
                else { return .pass }
                let workspace = point.monitorApproximation.activeWorkspace
                // Only over the managed layout: elsewhere ⌘⇧-click stays the app's
                guard workspace.frameSpaces.contains(where: { $0.rect.contains(point) }) else { return .pass }
                session = Session(workspace: workspace, origin: point, down: event.copy())
                Task.startUnstructured { @MainActor [switchMode] in await switchMode(Self.modeId) }
                watchEsc()
                return .consume
            case .leftMouseDragged:
                guard var session else { return .pass }
                if session.isCancelled() {
                    self.session = session
                    cancel()
                    return .consume
                }
                let drag = Self.rect(session.origin, point)
                if !session.dragged, max(drag.width, drag.height) < Self.clickSlop { return .consume }
                session.dragged = true
                session.selection = FrameSnap.select(drag, in: session.workspace.frameSpaces)
                self.session = session
                panel.show(session.selection?.outline ?? drag, hint: FrameSnap.hint(session.selection))
                return .consume
            case .leftMouseUp:
                guard var session else { return .pass }
                end()
                restoreMainMode()
                if !session.dragged, max(Self.rect(session.origin, point).width, Self.rect(session.origin, point).height) < Self.clickSlop {
                    replay(session.down, event)
                    return .consume
                }
                if session.isCancelled() { return .consume }
                if let selection = FrameSnap.select(Self.rect(session.origin, point), in: session.workspace.frameSpaces) {
                    apply(selection.camera, session.workspace)
                }
                return .consume
            default:
                return .pass
        }
    }

    /// Release: the rect camera on the union, through the stage like every camera move
    private func apply(_ camera: CGRect, _ workspace: Workspace) {
        guard TrayMenuModel.shared.isEnabled else { return }
        _ = workspace.changeCameraWithHistory {
            workspace.setCamera(rect: camera)
            return true
        }
        workspace.focusInsideCamera()
        scheduleCancellableCompleteRefreshSession(.globalObserver("frame"))
    }

    /// Not a rectangle after all: the app gets its ⌘⇧-click (e.g. Chrome's open link in a new tab)
    private func replay(_ down: CGEvent?, _ up: CGEvent) {
        guard let down, let up = up.copy() else { return }
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: EventTap.replayMarker)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func cancel() {
        guard session != nil else { return }
        session?.cancelled = true
        panel.hide()
    }

    private func end() {
        session = nil
        escWatch?.cancel()
        escWatch = nil
        panel.hide()
    }

    /// Queued behind the switch into `frame`, which may not have run yet on a quick drag
    private func restoreMainMode() {
        Task.startUnstructured { @MainActor [switchMode] in
            if activeMode == Self.modeId { await switchMode(mainModeId) }
        }
    }

    /// Esc runs `mode main` from the `frame` mode while the button is still down: hide the outline at once, not at
    /// the next pointer move
    private func watchEsc() {
        escWatch?.cancel()
        escWatch = Task.startUnstructured { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, var session = self.session else { return }
                let cancelled = session.isCancelled()
                self.session = session
                if cancelled {
                    self.cancel()
                    return
                }
            }
        }
    }

    static func rect(_ a: CGPoint, _ b: CGPoint) -> Rect {
        Rect(topLeftX: min(a.x, b.x), topLeftY: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
