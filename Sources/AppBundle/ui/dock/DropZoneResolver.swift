import Common
import CoreGraphics

/// Pure: rects in, zone out (plan §3). Precedence: screen edge, window edge band, window middle, float middle, Desktop
/// edge band, Desktop middle, empty. Docked windows and the Desktop never overlap, so the order between them only
/// matters at their shared borders. Floats lie on the Desktop: only their middle is a target (a tab drop, plan v0.5);
/// their edge band is still the Desktop's
enum DropZoneResolver {
    static func region(at point: CGPoint, in scene: DockScene, metrics: DockMetrics = .default) -> DropRegion {
        if let side = nearestSide(of: point, in: scene.monitorRect, within: { _ in metrics.screenEdgeBand }) {
            return .screenEdge(side)
        }
        if let tile = scene.tiles.first(where: { $0.rect.contains(point) }) {
            let rect = tile.rect
            let fractions: [(CardinalDirection, CGFloat)] = [
                (.left, (point.x - rect.minX) / rect.width),
                (.right, (rect.maxX - point.x) / rect.width),
                (.up, (point.y - rect.minY) / rect.height),
                (.down, (rect.maxY - point.y) / rect.height),
            ]
            let nearest = fractions.min(by: { $0.1 < $1.1 }).orDie()
            return nearest.1 < metrics.edgeBandFraction ? .windowEdge(windowId: tile.windowId, side: nearest.0) : .windowMiddle(windowId: tile.windowId)
        }
        guard let desktop = scene.desktopRect, desktop.contains(point) else { return .empty }
        if let float = scene.floats.first(where: { $0.rect.contains(point) }), isMiddle(point, of: float.rect, metrics) {
            return .windowMiddle(windowId: float.windowId)
        }
        let band = { (side: CardinalDirection) in
            min(metrics.desktopEdgeBandFraction * (side.orientation == .h ? desktop.width : desktop.height), metrics.desktopEdgeBandMax)
        }
        return nearestSide(of: point, in: desktop, within: band).map { .desktopEdge($0) } ?? .desktop
    }

    /// `dwell`: how long the pointer has been in the middle of this region's window
    static func zone(for region: DropRegion, dwell: Duration, metrics: DockMetrics = .default) -> DropZone {
        switch region {
            case .screenEdge(let side): .dockRoot(side: side)
            case .windowEdge(let id, let side): .split(target: .window(id), side: side)
            case .windowMiddle(let id): dwell >= metrics.middleDwell ? .tab(targetWindowId: id) : .none
            case .desktopEdge(let side): .split(target: .desktop, side: side)
            case .desktop: .float
            case .empty: .none
        }
    }

    private static func isMiddle(_ point: CGPoint, of rect: Rect, _ metrics: DockMetrics) -> Bool {
        let band = metrics.edgeBandFraction
        return point.x - rect.minX >= band * rect.width && rect.maxX - point.x >= band * rect.width &&
            point.y - rect.minY >= band * rect.height && rect.maxY - point.y >= band * rect.height
    }

    /// The side whose distance is smallest among those within their band. Points outside `rect` (e.g. on the menu
    /// bar) count as on its nearest side
    private static func nearestSide(of point: CGPoint, in rect: Rect, within band: (CardinalDirection) -> CGFloat) -> CardinalDirection? {
        let distances: [(CardinalDirection, CGFloat)] = [
            (.left, point.x - rect.minX),
            (.right, rect.maxX - point.x),
            (.up, point.y - rect.minY),
            (.down, rect.maxY - point.y),
        ]
        return distances.filter { $0.1 < band($0.0) }.min(by: { $0.1 < $1.1 })?.0
    }
}
