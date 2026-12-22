import AppKit
import Common

@MainActor
protocol DockOverlaySurface: AnyObject {
    func show(_ update: DragUpdate, on monitor: any Monitor)
    func hide()
}

/// The zone chip as a `DockSink`: the panel of the monitor under the pointer follows every update, all hide at drop.
/// Draws only; the stage preview and the drop ops are other sinks
@MainActor
final class DockOverlay: DockSink {
    private let monitorAt: @MainActor (CGPoint) -> any Monitor
    private let makeSurface: @MainActor (_ monitorId: Int) -> any DockOverlaySurface
    private var surfaces: [Int: any DockOverlaySurface] = [:]
    private var current: Int?

    init(
        monitorAt: @escaping @MainActor (CGPoint) -> any Monitor = { $0.monitorApproximation },
        makeSurface: @escaping @MainActor (_ monitorId: Int) -> any DockOverlaySurface = { _ in DockOverlayPanel() },
    ) {
        self.monitorAt = monitorAt
        self.makeSurface = makeSurface
    }

    func dragUpdated(_ update: DragUpdate) {
        let monitor = monitorAt(update.point)
        let id = monitor.monitorAppKitNsScreenScreensId
        if let current, current != id { surfaces[current]?.hide() }
        let surface = surfaces[id] ?? makeSurface(id)
        surfaces[id] = surface
        current = id
        surface.show(update, on: monitor)
    }

    func dragEnded(_ intent: DropIntent) {
        if let current { surfaces[current]?.hide() }
        current = nil
    }
}
