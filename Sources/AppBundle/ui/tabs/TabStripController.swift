import AppKit
import Common

/// What one group's strip shows (plan v0.5, `main.js:tabs`): one tab per child, icon and title, the active one filled
struct TabStripModel: Equatable {
    struct Tab: Equatable {
        let windowId: UInt32
        let title: String
        let bundleId: String?
        let isActive: Bool
    }

    /// The strip: the top `TabGeometry.stripHeight` of the group's rect
    let rect: Rect
    let tabs: [Tab]
}

extension TilingContainer {
    /// The tab windows in strip order: a tab that holds a container shows its most recent window
    var tabWindows: [Window] { children.compactMap(\.mostRecentWindowRecursive) }

    /// The tab that holds `window`
    func tab(holding window: Window) -> TreeNode? { window.parentsWithSelf.first { $0.parent === self } }

    @MainActor func stripModel(titles: [UInt32: String]) -> TabStripModel? {
        guard layout == .tabs, let rect = lastAppliedLayoutPhysicalRect else { return nil }
        let active = mostRecentChild?.mostRecentWindowRecursive
        return TabStripModel(rect: TabGeometry.stripRect(group: rect), tabs: tabWindows.map { window in
            TabStripModel.Tab(
                windowId: window.windowId,
                title: titles[window.windowId] ?? window.app.name ?? "",
                bundleId: window.app.rawAppBundleId,
                isActive: window === active,
            )
        })
    }
}

extension Workspace {
    /// The tab groups this workspace shows at rest: docked ones in the camera, floating ones on a Desktop it shows
    @MainActor var visibleTabGroups: [TilingContainer] {
        var result: [TilingContainer] = []
        func visit(_ node: TreeNode) {
            if let group = node as? TilingContainer, group.layout == .tabs {
                result.append(group)
                return
            }
            if let desktop = node as? Desktop {
                result += desktop.floatGroups
                return
            }
            node.children.forEach(visit)
        }
        visit(cameraNode)
        return result
    }
}

/// The strip's actions on the tree (plan v0.5). Each leaves layout to the refresh session that follows
@MainActor
enum TabActions {
    /// Click a tab: it becomes the active one and takes focus. The camera stays where it is
    static func select(_ window: Window) {
        guard let group = window.tabGroup ?? window.parentsWithSelf.lazy.compactMap(\.tabGroup).first else { return }
        group.tab(holding: window)?.markAsMostRecentChild()
        _ = window.focusWindow()
    }

    /// The window leaves its group and floats at `rect` (film 0:21). The group dissolves into its last tab at the next
    /// normalization when one is left (`Desktop.normalizeFloatGroups`, `unbindEmptyAndAutoFlatten`)
    static func tearOff(_ window: Window, to rect: Rect) {
        guard window.tabGroup != nil, let workspace = window.nodeWorkspace else { return }
        window.unbindFromParent()
        window.bindAsFloat(to: workspace, at: rect)
    }

    /// "Move to New Window": a tear-off in place, a strip's height down and right of where the tab stood, clamped into
    /// the Desktop
    static func moveToNewWindow(_ window: Window) {
        guard let group = window.tabGroup, let groupRect = group.lastAppliedLayoutPhysicalRect else { return }
        let content = TabGeometry.contentRect(group: groupRect)
        let offset = TabGeometry.stripHeight
        tearOff(window, to: Rect(topLeftX: content.topLeftX + offset, topLeftY: content.topLeftY + offset, width: content.width, height: content.height))
    }

    static func closeAll(_ group: TilingContainer) {
        for window in group.allLeafWindowsRecursive { window.closeAxWindow() }
    }

    static func minimizeAll(_ group: TilingContainer) {
        for case let window as MacWindow in group.allLeafWindowsRecursive { window.setNativeMinimized(true) }
    }

    /// The strip's green control is the group's green button: a docked group floats at its rect, a floating group docks
    /// at the screen edge nearest its centre, as one node (`GreenButtonPlan`)
    @discardableResult
    static func toggleDock(_ group: TilingContainer) -> Bool {
        guard let active = group.mostRecentWindowRecursive, let workspace = group.nodeWorkspace else { return false }
        return GreenButtonController.shared.toggle(active, in: workspace)
    }
}

/// One `TabStripPanel` per visible tab group (plan v0.5). Rebuilt on every refresh and hidden while the stage moves
/// pictures, like the seams (`SeamController`); in motion the stage draws the strip (`StageLayerTree`). A drag out of
/// a strip runs on the title-bar drag path, so docking precedence applies during the same drag
@MainActor
final class TabStripController {
    static let shared = TabStripController()
    /// Pointer travel before a press on a strip becomes a drag
    static let dragThreshold: CGFloat = 4
    private static let maxCachedPanels = 8

    private var panels: [TabStripPanel] = []
    private(set) var titles: [UInt32: String] = [:]
    private var titleTask: Task<Void, Never>?
    private(set) var drag: StripDrag?

    private init() {}

    func refresh() {
        guard TrayMenuModel.shared.isEnabled, !isLayoutFrozen else {
            panels.filter { $0 !== drag?.panel }.forEach { $0.orderOut(nil) }
            return
        }
        let groups = monitors.flatMap { $0.activeWorkspace.visibleTabGroups }
        let strips = groups.compactMap { group in group.stripModel(titles: titles).map { (group, $0) } }
        let shown = strips.filter { $0.0 !== drag?.group }
        var free = panels.filter { $0 !== drag?.panel }
        while free.count < shown.count {
            let panel = TabStripPanel()
            panels.append(panel)
            free.append(panel)
        }
        for (panel, (group, model)) in zip(free, shown) { panel.show(model, group: group) }
        let unused = Array(free.dropFirst(shown.count))
        unused.forEach { $0.orderOut(nil) }
        let excess = panels.count - max(shown.count + (drag != nil ? 1 : 0), Self.maxCachedPanels)
        if excess > 0 {
            let toDrop = Set(unused.prefix(excess).map(ObjectIdentifier.init))
            panels.removeAll { toDrop.contains(ObjectIdentifier($0)) }
        }
        fetchTitles(groups.flatMap(\.tabWindows))
    }

    /// Titles come from AX, so they arrive after the strips; the panels redraw in place when they change
    private func fetchTitles(_ windows: [Window]) {
        titleTask?.cancel()
        let liveIds = Set(windows.map(\.windowId))
        titles = titles.filter { liveIds.contains($0.key) }
        guard !windows.isEmpty else { return }
        titleTask = Task.startUnstructured { @MainActor [weak self] in
            var fresh: [UInt32: String] = [:]
            for window in windows {
                if let title = try? await window.getTitle(.cancellable), !title.isEmpty { fresh[window.windowId] = title }
            }
            guard let self, !Task.isCancelled else { return }
            let changed = fresh.contains { self.titles[$0.key] != $0.value }
            titles.merge(fresh) { _, new in new }
            if changed { panels.filter(\.isVisible).forEach { $0.reload(titles: self.titles) } }
        }
    }

    // MARK: Drags out of a strip

    struct StripDrag {
        enum Kind {
            /// A press on a tab: a click, or a tear-off once the pointer leaves the strip
            case tab(Window)
            /// A press on the strip's background: the whole group moves
            case group
            /// The tab is a float under the pointer now
            case tornOff(Window)
        }

        let panel: TabStripPanel
        let group: TilingContainer
        let start: CGPoint
        var kind: Kind
        /// The moving window's frame when the drag started moving it, and the pointer then
        var frame: Rect?
        var anchor: CGPoint
        var isMoving = false
    }

    /// Points are global, top-left origin
    func press(_ window: Window?, group: TilingContainer, panel: TabStripPanel, at point: CGPoint) {
        guard TrayMenuModel.shared.isEnabled else { return }
        drag = StripDrag(panel: panel, group: group, start: point, kind: window.map { .tab($0) } ?? .group, anchor: point)
    }

    func dragged(to point: CGPoint) {
        guard TrayMenuModel.shared.isEnabled, var drag else { return }
        defer { self.drag = drag }
        if !drag.isMoving {
            guard hypot(point.x - drag.start.x, point.y - drag.start.y) >= Self.dragThreshold else { return }
            switch drag.kind {
                case .tab(let window):
                    // Inside the strip a tab doesn't move; leaving it tears the tab off
                    guard !drag.panel.stripRect.insetBy(-Self.dragThreshold).contains(point) else { return }
                    guard let content = window.lastAppliedLayoutPhysicalRect ?? drag.group.lastAppliedLayoutPhysicalRect.map(TabGeometry.contentRect(group:)) else { return }
                    let rect = Rect(topLeftX: point.x - content.width / 2, topLeftY: point.y - TabGeometry.stripHeight / 2, width: content.width, height: content.height)
                    TabActions.tearOff(window, to: rect)
                    drag.kind = .tornOff(window)
                    begin(&drag, window: window, frame: rect, at: point)
                    window.setAxFrame(rect.topLeftCorner, rect.size)
                    scheduleCancellableCompleteRefreshSession(.globalObserver("tabStrip"))
                case .group:
                    guard let window = drag.group.mostRecentWindowRecursive, let frame = window.lastAppliedLayoutPhysicalRect else { return }
                    begin(&drag, window: window, frame: frame, at: drag.start)
                case .tornOff:
                    return
            }
        }
        guard let window = movingWindow(drag), let frame = drag.frame else { return }
        let moved = frame.moved(by: point - drag.anchor)
        window.setAxFrame(moved.topLeftCorner, nil)
        if case .group = drag.kind { drag.panel.place(TabGeometry.stripRect(group: TabGeometry.groupRect(content: moved))) }
        drag.panel.alphaValue = isLayoutFrozen || drag.kind.isTornOff ? 0 : 1
        AxDragEventSource.shared.windowMoved(window, at: point)
    }

    func released(at point: CGPoint) {
        guard let drag else { return }
        self.drag = nil
        drag.panel.alphaValue = 1
        guard TrayMenuModel.shared.isEnabled else {
            if drag.isMoving { _ = clearManipulatedWithMouse() }
            return
        }
        guard drag.isMoving else {
            guard case .tab(let window) = drag.kind, let token: RunSessionGuard = .isServerEnabled else { return }
            // A light session, like a command: it syncs the new focus to macOS and lays out once
            Task.startUnstructured {
                try await runLightSession(.globalObserver("tabStrip"), token) { TabActions.select(window) }
            }
            return
        }
        if DragSession.shared.sink != nil {
            AxDragEventSource.shared.mouseUp(at: point)
            return
        }
        // No dock drops: a float or a floating group stays where it was let go, anything docked goes back
        if let frame = drag.frame, let window = movingWindow(drag) {
            let moved = frame.moved(by: point - drag.anchor)
            if window.parent is Desktop { window.placeFloat(at: moved) }
            if drag.group.isFloatingGroup, case .group = drag.kind { drag.group.placeFloat(at: TabGeometry.groupRect(content: moved)) }
        }
        _ = clearManipulatedWithMouse()
        scheduleCancellableCompleteRefreshSession(.globalObserver("tabStrip"))
    }

    private func begin(_ drag: inout StripDrag, window: Window, frame: Rect, at down: CGPoint) {
        drag.isMoving = true
        drag.frame = frame
        drag.anchor = down
        currentlyManipulatedWithMouseWindowId = window.windowId
        MouseDownTracker.shared.record(MouseDown(point: down, windowId: window.windowId, windowFrame: frame))
    }

    private func movingWindow(_ drag: StripDrag) -> Window? {
        switch drag.kind {
            case .tornOff(let window): window
            case .group: drag.group.mostRecentWindowRecursive
            case .tab: nil
        }
    }
}

extension TabStripController.StripDrag.Kind {
    fileprivate var isTornOff: Bool {
        if case .tornOff = self { return true }
        return false
    }
}

extension Rect {
    fileprivate func moved(by delta: CGPoint) -> Rect {
        Rect(topLeftX: topLeftX + delta.x, topLeftY: topLeftY + delta.y, width: width, height: height)
    }

    fileprivate func insetBy(_ d: CGFloat) -> Rect {
        Rect(topLeftX: topLeftX + d, topLeftY: topLeftY + d, width: width - 2 * d, height: height - 2 * d)
    }
}
