import AppKit
import Common

/// One stage panel per monitor. Fakeable so the controller runs without a window server
@MainActor
protocol StagePresenter: AnyObject {
    /// Tiles at their current rects: the screen looks unchanged
    func show(_ monitor: any Monitor, tiles: [StageTile])
    /// A later call for the same monitor retargets from where the tiles are drawn now and supersedes `completion`
    func animate(_ monitor: any Monitor, to targets: [UInt32: Rect], duration: TimeInterval, completion: @escaping @MainActor () -> Void)
    /// Interactive mode (plan §5.2): springs the listed tiles from where they are drawn now, puts the dragged
    /// window's tile at `thumbnail` under the pointer (no spring) and draws the frosted `preview`. Nil clears them
    func retarget(_ monitor: any Monitor, to targets: [UInt32: Rect], preview: Rect?, thumbnail: (windowId: UInt32, rect: Rect)?, duration: TimeInterval)
    func fadeOut()
    /// Immediately, e.g. `enable off`
    func hide()
}

/// The dragged window's picture while dragging (plan §3.2): at most `maxSide` on its long side, keeping the point
/// that was grabbed under the pointer
struct StageThumbnail: Equatable {
    static let maxSide: CGFloat = 240

    let windowId: UInt32
    /// Pointer at mouse-down, global top-left points
    let grab: CGPoint
    /// Pointer now
    let pointer: CGPoint
    /// The window's rect at mouse-down. Nil: its rect when the pictures went up
    var origin: Rect? = nil

    /// `windowRect`: the window's rect at mouse-down
    func frame(windowRect: Rect) -> Rect {
        let long = max(windowRect.width, windowRect.height)
        let scale = long > Self.maxSide ? Self.maxSide / long : 1
        let u = windowRect.width > 0 ? (grab.x - windowRect.topLeftX) / windowRect.width : 0.5
        let v = windowRect.height > 0 ? (grab.y - windowRect.topLeftY) / windowRect.height : 0.5
        let width = windowRect.width * scale, height = windowRect.height * scale
        return Rect(topLeftX: pointer.x - u * width, topLeftY: pointer.y - v * height, width: width, height: height)
    }
}

/// Every layout change runs as one picture motion (plan §5): pictures at the rects of the last layout, a spring to
/// the new targets, then the real layout once, a settle poll and a fade. Commands only change the tree; the stage
/// compares each visible workspace's targets with what the last layout applied
@MainActor
final class StageController {
    static let shared = StageController()
    static let moveTolerance: CGFloat = 2
    static let settleTolerance: CGFloat = 2
    static let settleTimeout: Duration = .milliseconds(250)
    static let settlePollInterval: Duration = .milliseconds(16)
    static let runRealLayout: @MainActor () async -> Void = {
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        _ = try? await runLightSession(.stage, token) {}
    }

    enum Phase {
        case idle, capturing, animating, applying, settling
        /// Drags and seams: pictures follow `retarget` until `endInteractive`
        case interactive
        /// `endInteractive(commit: true)`: the next layout pass hands over to a transition
        case committing
    }

    var presenter: (any StagePresenter)?
    var provider: (any StagePictureProvider)?
    var applyLayout: @MainActor () async -> Void = StageController.runRealLayout
    /// Every window's layout target by window id, floats included once the Desktop places them (plan §2.2)
    var layoutTargets: @MainActor (Workspace) -> [UInt32: Rect] = { $0.cameraTargets }
    private(set) var phase = Phase.idle
    /// Awaited by tests
    private(set) var task: Task<Void, Never>?
    /// Per visible workspace: the targets the last layout applied. No entry: first layout after startup, or the
    /// workspace was not visible, so there is nothing to animate from
    private var rest: [ObjectIdentifier: [UInt32: Rect]] = [:]
    /// Moved by the user's mouse since the last layout: drawn where they are, never animated
    private var untracked: Set<UInt32> = []
    private var staged: [ObjectIdentifier: Workspace] = [:]
    private var animated: [ObjectIdentifier: [UInt32: Rect]] = [:]
    private var transitionId = 0
    /// Bumped per animate batch: only the newest batch's completion applies the layout
    private var motionId = 0
    private var generation: UInt64 = 0
    private var interactive: Interactive?

    private struct Change {
        let workspace: Workspace
        let from: [UInt32: Rect]
    }

    private struct Interactive {
        let workspace: Workspace
        /// Tile rects at `beginInteractive`: where a cancel springs back to
        let begin: [UInt32: Rect]
        var last: (targets: [UInt32: Rect], preview: Rect?, thumbnail: StageThumbnail?)?
    }

    private init() {}

    /// Real windows must not move while pictures stand in for them
    var isAnimating: Bool {
        switch phase {
            case .capturing, .animating, .interactive, .committing: true
            case .idle, .applying, .settling: false
        }
    }

    /// Called by `layoutWorkspaces` before laying out. True: the stage owns this motion, skip the layout
    func interceptLayout() -> Bool {
        if let manipulated = currentlyManipulatedWithMouseWindowId { untracked.insert(manipulated) }
        guard config.stage.enabled, TrayMenuModel.shared.isEnabled, presenter != nil else {
            // Disabled mid-drag or mid-seam (e.g. config reload): no layout pass would ever end the session
            if phase == .interactive || phase == .committing { tearDown() }
            if !isLayoutFrozen { recordRest() }
            return isAnimating
        }
        switch phase {
            case .capturing, .interactive:
                // Targets are read when the pictures are ready, so they already include this change
                return true
            case .committing:
                handOver()
                return true
            case .animating:
                retargetMotion()
                return true
            case .applying:
                recordRest()
                return false
            case .idle, .settling:
                // A native move or resize under an opaque stage would vanish: lay out directly meanwhile
                if currentlyManipulatedWithMouseWindowId == nil, begin() { return true }
                recordRest()
                return false
        }
    }

    /// `enable off` and quit: no stage, windows stay real
    func tearDown() {
        transitionId += 1
        task?.cancel()
        task = nil
        rest = [:]
        untracked = []
        staged = [:]
        animated = [:]
        interactive = nil
        phase = .idle
        presenter?.hide()
    }

    // MARK: Interactive mode (plan §5.2)

    /// Drags and seams: pictures of `workspace` at the rects of the last layout, real windows frozen until
    /// `endInteractive`. Mid-transition it continues from the pictures already on screen. False: no stage
    @discardableResult
    func beginInteractive(_ workspace: Workspace) async -> Bool {
        guard config.stage.enabled, TrayMenuModel.shared.isEnabled, let presenter, workspace.isVisible else { return false }
        let key = ObjectIdentifier(workspace)
        let from = rest[key] ?? stageTargets(workspace)
        switch phase {
            case .animating where staged[key] != nil:
                transitionId += 1
                motionId += 1
                interactive = Interactive(workspace: workspace, begin: animated[key] ?? from)
                phase = .interactive
                return true
            case .interactive, .committing:
                return interactive?.workspace === workspace
            case .idle, .settling, .capturing, .animating, .applying:
                break
        }
        transitionId += 1
        generation += 1
        let id = transitionId
        phase = .capturing
        staged = [key: workspace]
        animated = [:]
        task?.cancel()
        task = nil
        interactive = Interactive(workspace: workspace, begin: from)
        let tiles = await tiles(for: Change(workspace: workspace, from: from), animating: false)
        guard id == transitionId, phase == .capturing else { return false }
        presenter.show(workspace.workspaceMonitor, tiles: tiles)
        phase = .interactive
        if let last = interactive?.last {
            retarget(last.targets, preview: last.preview, thumbnail: last.thumbnail)
        }
        return true
    }

    /// Springs the tiles to `targets` from where they are drawn now: on every drop-zone change and seam move.
    /// `preview` is the frosted after-rect, `thumbnail` the dragged window under the pointer. Before the pictures
    /// are ready the newest call is kept and applied once they are
    func retarget(_ targets: [UInt32: Rect], preview: Rect? = nil, thumbnail: StageThumbnail? = nil) {
        guard var state = interactive else { return }
        state.last = (targets, preview, thumbnail)
        interactive = state
        guard phase == .interactive else { return }
        let thumbnailFrame = thumbnail.flatMap { t in (t.origin ?? state.begin[t.windowId]).map { (t.windowId, t.frame(windowRect: $0)) } }
        var springs = targets
        if let thumbnail { springs[thumbnail.windowId] = nil }
        presenter?.retarget(state.workspace.workspaceMonitor, to: springs, preview: preview, thumbnail: thumbnailFrame, duration: duration)
    }

    // MARK: Interactive scaling (v0.5 pinch and pan)

    /// A pinch or pan step: like `retarget`, but the tiles follow the fingers within `followDuration` instead of the
    /// layout motion's spring, so the whole layout scales as one picture while the gesture runs (film 1:59.25)
    static let followDuration: TimeInterval = 0.08

    /// Unoptimized: the CI toolchain's CopyPropagation crashes on this function, as on `handOver`
    @_optimize(none)
    func follow(_ targets: [UInt32: Rect]) {
        guard var state = interactive else { return }
        state.last = (targets, nil, nil)
        interactive = state
        guard phase == .interactive else { return }
        presenter?.retarget(state.workspace.workspaceMonitor, to: targets, preview: nil, thumbnail: nil, duration: Self.followDuration)
    }

    /// commit: the tree already holds the change (e.g. `applyDrop` ran); the next refresh session hands over from the
    /// presentation frames to the real layout. One is requested here in case the caller's session already ran;
    /// sessions coalesce, so it costs nothing when one is pending. Otherwise the tiles spring back to where they began and
    /// the real layout is applied again. Unoptimized for the same CopyPropagation crash as `handOver`
    @_optimize(none)
    func endInteractive(commit: Bool) {
        guard let state = interactive else { return }
        switch phase {
            case .interactive:
                if commit {
                    phase = .committing
                    requestLayoutAfterAbort()
                    return
                }
                interactive = nil
                if let dragged = state.last?.thumbnail?.windowId { untracked.remove(dragged) }
                presenter?.retarget(state.workspace.workspaceMonitor, to: [:], preview: nil, thumbnail: nil, duration: duration)
                phase = .animating
                motionId += 1
                animate(state.workspace, to: state.begin, motionId)
            case .capturing:
                // Pictures never showed: nothing to hand over
                transitionId += 1
                interactive = nil
                staged = [:]
                phase = .idle
                if commit { requestLayoutAfterAbort() }
            case .idle, .animating, .applying, .settling, .committing:
                break
        }
    }

    /// A committed or aborted session's tree change has to reach the screen even when no refresh session is pending
    var requestLayoutAfterAbort: @MainActor () -> Void = {
        scheduleCancellableCompleteRefreshSession(.stage)
    }

    /// Unoptimized: CopyPropagation in the Swift 6.4 release optimizer crashes on this function (ownership verifier)
    @_optimize(none)
    private func handOver() {
        guard let state = interactive else { phase = .idle; return }
        interactive = nil
        // The dragged window was the mouse's during the drag; now it lands, and its thumbnail grows into its slot
        if let dragged = state.last?.thumbnail?.windowId { untracked.remove(dragged) }
        presenter?.retarget(state.workspace.workspaceMonitor, to: [:], preview: nil, thumbnail: nil, duration: duration)
        phase = .animating
        motionId += 1
        animate(state.workspace, to: stageTargets(state.workspace), motionId)
    }

    // MARK: Transitions (plan §5.1)

    /// Targets the stage animates to: docked windows (and, with the Desktop model, floats) by window id. The window
    /// the user is moving stays out
    private func stageTargets(_ workspace: Workspace) -> [UInt32: Rect] {
        var targets = layoutTargets(workspace)
        if let manipulated = currentlyManipulatedWithMouseWindowId { targets[manipulated] = nil }
        return targets
    }

    private func recordRest() {
        for workspace in Workspace.all {
            rest[ObjectIdentifier(workspace)] = workspace.isVisible ? stageTargets(workspace) : nil
        }
        untracked = currentlyManipulatedWithMouseWindowId.map { [$0] } ?? []
    }

    private func begin() -> Bool {
        let moving: [Change] = Workspace.all.compactMap { workspace in
            guard workspace.isVisible, let from = rest[ObjectIdentifier(workspace)] else { return nil }
            return moves(workspace, from: from, to: stageTargets(workspace)) ? Change(workspace: workspace, from: from) : nil
        }
        if moving.isEmpty { return false }
        transitionId += 1
        generation += 1
        let id = transitionId
        phase = .capturing
        staged = Dictionary(moving.map { (ObjectIdentifier($0.workspace), $0.workspace) }, uniquingKeysWith: { a, _ in a })
        animated = [:]
        task?.cancel()
        task = Task.startUnstructured { @MainActor [self] in await self.run(moving, id) }
        return true
    }

    /// A window moving more than the tolerance, or entering or leaving the screen. A new float appears at its own
    /// frame, so it moves nothing
    private func moves(_ workspace: Workspace, from: [UInt32: Rect], to: [UInt32: Rect]) -> Bool {
        let screen = workspace.workspaceMonitor.visibleRect
        for id in Set(from.keys).union(to.keys).subtracting(untracked) {
            let a = from[id], b = to[id]
            if a.map({ !$0.intersects(screen) }) ?? true, b.map({ !$0.intersects(screen) }) ?? true { continue }
            switch (a, b) {
                case (nil, _): if Window.get(byId: id)?.isFloating != true { return true }
                case (_, nil): return true
                case (let a?, let b?): if !a.isClose(to: b, tolerance: Self.moveTolerance) { return true }
            }
        }
        return false
    }

    private func run(_ changes: [Change], _ id: Int) async {
        var shows: [(monitor: any Monitor, tiles: [StageTile])] = []
        for change in changes {
            let tiles = await tiles(for: change, animating: true)
            guard id == transitionId else { return }
            shows.append((change.workspace.workspaceMonitor, tiles))
        }
        guard let presenter else { return }
        for (monitor, tiles) in shows { presenter.show(monitor, tiles: tiles) }
        phase = .animating
        motionId += 1
        for change in changes { animate(change.workspace, to: stageTargets(change.workspace), motionId) }
    }

    /// Docked tiles first, floats last (on top). Windows on screen before the change start at their last laid-out
    /// rect; appearing docked windows grow from their split edge; closed windows have no picture
    private func tiles(for change: Change, animating: Bool) async -> [StageTile] {
        let workspace = change.workspace
        let monitor = workspace.workspaceMonitor
        let screen = monitor.visibleRect
        let scale = NSScreen.screens.getOrNil(atIndex: monitor.monitorAppKitNsScreenScreensId - 1)?.backingScaleFactor ?? 2
        let targets = stageTargets(workspace)
        let floats = workspace.floats
        // Floats without a target (no Desktop placement yet) are drawn where they are and never move
        var floatRects: [UInt32: Rect] = [:]
        for window in floats where change.from[window.windowId] == nil {
            floatRects[window.windowId] = try? await window.getAxRect(.nonCancellable)
        }
        var starts: [(window: Window, rect: Rect, capture: Bool, isFloating: Bool)] = []
        // A collapsed window is parked under its tile: the display shot has no picture of it
        let collapsed = CollapseController.shared.collapsedAtRest
        for window in workspace.rootTilingContainer.dockedWindowsRecursive + floats {
            let windowId = window.windowId
            let isFloating = window.isFloating
            if untracked.contains(windowId), let rect = targets[windowId] ?? change.from[windowId] {
                starts.append((window, rect, rect.intersects(screen), isFloating))
            } else if let from = change.from[windowId] {
                starts.append((window, from, from.intersects(screen) && !collapsed.contains(windowId), isFloating))
            } else if let rect = floatRects[windowId] {
                starts.append((window, rect, true, true))
            } else if animating, !isFloating, let target = targets[windowId], target.intersects(screen) {
                starts.append((window, growStart(window, target), true, false))
            }
        }
        starts = starts.filter { !$0.isFloating } + starts.filter(\.isFloating)
        let requests = starts.compactMap { start in
            start.capture
                ? StagePictureRequest(
                    windowId: start.window.windowId,
                    generation: generation,
                    rect: (start.rect.width > 0 && start.rect.height > 0 ? start.rect : targets[start.window.windowId] ?? start.rect).cgRect,
                    // Appearing windows are not where the display shot would cut them: capture them alone
                    isFloating: start.isFloating || change.from[start.window.windowId] == nil,
                )
                : nil
        }
        let display = StageDisplay(frame: monitor.rect.cgRect, backingScale: scale)
        let pictures = await provider?.pictures(requests, on: display) ?? [:]
        return starts.map { start in
            let window = start.window
            let image = pictures[window.windowId]?.image ?? provider?.cachedPicture(for: window.windowId) ?? stageFallbackPicture(
                info: StageTileInfo(title: "", appName: window.app.name ?? "", bundleId: window.app.rawAppBundleId),
                pointSize: (targets[window.windowId] ?? start.rect).size,
                backingScale: scale,
            )
            return StageTile(windowId: window.windowId, rect: start.rect, bundleId: window.app.rawAppBundleId, image: image)
        }
    }

    /// A zero-width line at the edge the window shares with its previous sibling (its next one when first), so it
    /// grows into the space its neighbours give up
    private func growStart(_ window: Window, _ target: Rect) -> Rect {
        guard let parent = window.parent as? TilingContainer else { return target }
        return stageGrowStart(target, orientation: parent.orientation, fromLeadingEdge: (window.ownIndex ?? 0) > 0)
    }

    private var duration: TimeInterval { TimeInterval(max(config.stage.durationMs, 0)) / 1000 }

    /// Untracked windows stay where they are drawn
    private func animate(_ workspace: Workspace, to targets: [UInt32: Rect], _ motion: Int) {
        let targets = targets.filter { !untracked.contains($0.key) }
        animated[ObjectIdentifier(workspace)] = targets
        let motionDuration = duration
        presenter?.animate(workspace.workspaceMonitor, to: targets, duration: motionDuration) { [weak self] in
            self?.finish(motion)
        }
        // Watchdog: if a display disappears mid-animation and never invokes completion, settle instead of freezing layout
        Task.startUnstructured { @MainActor [weak self] in
            let watchdogSeconds = max(motionDuration, 0) + 1.0
            try? await Task.sleep(for: .milliseconds(Int((watchdogSeconds * 1000).rounded())))
            guard let self, phase == .animating, motionId == motion else { return }
            finish(motion)
        }
    }

    /// A change while the tiles are in flight springs them on from where they are
    private func retargetMotion() {
        var retargets: [Workspace] = []
        for (key, workspace) in staged {
            let targets = stageTargets(workspace).filter { !untracked.contains($0.key) }
            guard let current = animated[key] else { continue }
            let same = current.count == targets.count && targets.allSatisfy { id, rect in
                current[id].map { $0.isClose(to: rect, tolerance: Self.moveTolerance) } ?? false
            }
            if !same { retargets.append(workspace) }
        }
        if retargets.isEmpty { return }
        motionId += 1
        for workspace in retargets { animate(workspace, to: stageTargets(workspace), motionId) }
    }

    private func finish(_ motion: Int) {
        guard motion == motionId, phase == .animating else { return }
        let id = transitionId
        phase = .applying
        task = Task.startUnstructured { @MainActor [self] in
            await applyLayout()
            guard id == transitionId else { return }
            recordRest()
            phase = .settling
            await settle(id)
            guard id == transitionId else { return }
            presenter?.fadeOut()
            staged = [:]
            animated = [:]
            phase = .idle
        }
    }

    /// Waits until the real windows report their new frames (AX is async in most apps), at most `settleTimeout`.
    /// A float whose app refuses the frame (minimum size) keeps its placement: the read-back size goes to
    /// `Window.floatReadBackSize` and stays until the placement is rewritten (plan §2.2). What each window took, or
    /// still refuses at the timeout, teaches `MinSizeCache`; a change re-lays out, since it may collapse the window.
    /// Docked windows only: a float of the same app sized by its fractions would make the cache forget a docked window's
    /// minimum, and the docked window would re-teach it, collapse and un-collapse on every settle
    private func settle(_ id: Int) async {
        let deadline = ContinuousClock.now + Self.settleTimeout
        var waiting = staged.values.flatMap { workspace in
            let parked = workspace.windowsToPark.toSet()
            return workspace.rootTilingContainer.dockedWindowsRecursive.filter { !parked.contains($0) } + workspace.floats
        }
        let cache = MinSizeCache.shared
        let minSizesBefore = cache.all
        while !waiting.isEmpty {
            var next: [Window] = []
            var refusedDocked: [(window: Window, target: Rect, actual: Rect)] = []
            var refusedFloats: [(window: Window, actual: Rect)] = []
            for window in waiting {
                guard let target = window.lastAppliedLayoutPhysicalRect else { continue }
                let actual = try? await window.getAxRect(.nonCancellable)
                if let actual, actual.isClose(to: target, tolerance: Self.settleTolerance) {
                    if window.isFloating {
                        window.floatReadBackSize = nil
                    } else {
                        cache.record(bundleId: window.app.rawAppBundleId, target: target, actual: actual)
                    }
                    continue
                }
                next.append(window)
                if let actual {
                    if window.isFloating {
                        refusedFloats.append((window, actual))
                    } else {
                        refusedDocked.append((window, target, actual))
                    }
                }
            }
            waiting = next
            if id != transitionId { return }
            if waiting.isEmpty || ContinuousClock.now >= deadline {
                for (window, target, actual) in refusedDocked {
                    cache.record(bundleId: window.app.rawAppBundleId, target: target, actual: actual)
                }
                for (window, actual) in refusedFloats {
                    window.floatReadBackSize = actual.size
                }
                if cache.all != minSizesBefore { requestLayoutAfterAbort() }
                return
            }
            try? await Task.sleep(for: Self.settlePollInterval)
        }
    }
}

/// See `StageController.growStart`
func stageGrowStart(_ target: Rect, orientation: Orientation, fromLeadingEdge: Bool) -> Rect {
    switch orientation {
        case .h:
            Rect(topLeftX: fromLeadingEdge ? target.minX : target.maxX, topLeftY: target.topLeftY, width: 0, height: target.height)
        case .v:
            Rect(topLeftX: target.topLeftX, topLeftY: fromLeadingEdge ? target.minY : target.maxY, width: target.width, height: 0)
    }
}

/// The real stage: one `StagePanel` per monitor
@MainActor
final class StagePanelPresenter: StagePresenter {
    private var panels: [Int: StagePanel] = [:]

    func show(_ monitor: any Monitor, tiles: [StageTile]) {
        let activeIds = Set(monitors.map(\.monitorAppKitNsScreenScreensId))
        for id in panels.keys where !activeIds.contains(id) && id != monitor.monitorAppKitNsScreenScreensId {
            panels.removeValue(forKey: id)?.orderOut(nil)
        }
        let panel = panels[monitor.monitorAppKitNsScreenScreensId] ?? StagePanel()
        panels[monitor.monitorAppKitNsScreenScreensId] = panel
        panel.show(monitor: monitor, tiles: tiles, wallpaper: StagePanel.wallpaper(for: monitor))
    }

    func animate(_ monitor: any Monitor, to targets: [UInt32: Rect], duration: TimeInterval, completion: @escaping @MainActor () -> Void) {
        guard let panel = panels[monitor.monitorAppKitNsScreenScreensId] else {
            completion()
            return
        }
        panel.animate(to: targets, duration: duration, completion: completion)
    }

    func retarget(_ monitor: any Monitor, to targets: [UInt32: Rect], preview: Rect?, thumbnail: (windowId: UInt32, rect: Rect)?, duration: TimeInterval) {
        panels[monitor.monitorAppKitNsScreenScreensId]?.retarget(to: targets, preview: preview, thumbnail: thumbnail, duration: duration)
    }

    func fadeOut() {
        for panel in panels.values where panel.isVisible { panel.fadeOut() }
    }

    func hide() {
        for panel in panels.values { panel.orderOut(nil) }
    }
}

extension Rect {
    var cgRect: CGRect { CGRect(x: topLeftX, y: topLeftY, width: width, height: height) }

    func intersects(_ other: Rect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }

    func isClose(to other: Rect, tolerance: CGFloat) -> Bool {
        abs(minX - other.minX) <= tolerance && abs(minY - other.minY) <= tolerance &&
            abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}
