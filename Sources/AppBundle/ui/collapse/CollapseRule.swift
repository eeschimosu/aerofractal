import AppKit
import Common

/// Something too small to use, drawn at rest by a `CollapsedPanel` over its parked windows (spec §Nesting)
struct CollapsedTile: Equatable {
    enum Kind: Equatable {
        /// A window, or a tab group as one window: its app's colour and icon. A click puts the camera on it
        case icon(windowId: UInt32)
        /// A container whose children all collapsed: one tile lined with its splits, no icons. A double-click puts the
        /// camera on it. `lines` are the gap strips between children, nested groups' included
        case group(lines: [Rect])
    }

    enum Target: Equatable {
        case window(UInt32)
        /// A container, by its `FrozenContainer.key`
        case container(ObjectIdentifier)
    }

    let kind: Kind
    let rect: Rect
    /// Where the camera goes on a click
    let target: Target
    /// Every window under the tile. All of them park
    let windowIds: [UInt32]
}

/// Which docked windows collapse under the camera: a pure function of the frozen camera node and its geometry
enum CollapseRule {
    /// A tab group shows one child at a time, so it collapses as one window, judged by its whole group rect
    static func isSingleTile(_ container: FrozenContainer) -> Bool { container.layout == .tabs }

    /// A rect this close to the cached minimum is the minimum itself, read back (`StageController.settleTolerance`)
    static let minSizeTolerance: CGFloat = 2

    /// A window collapses below `below` on either side, or below its app's cached minimum (`minSize`). The camera node
    /// fills the screen, so it never collapses itself; floats and the Desktop never do, and neither does a container
    /// that holds the Desktop
    static func tiles(_ cameraNode: FrozenTreeNode, geometry: TreeGeometry, below: CGSize, minSize: @escaping (UInt32) -> CGSize?) -> [CollapsedTile] {
        guard case .container(let root) = cameraNode, !isSingleTile(root) else { return [] }
        let rule = Rule(geometry: geometry, below: below, minSize: minSize)
        return root.children.flatMap { rule.visit($0).tiles }
    }

    private enum Outcome {
        /// Not collapsed as a whole; the tiles inside it
        case open([CollapsedTile])
        case collapsed(CollapsedTile)

        var tiles: [CollapsedTile] {
            switch self {
                case .open(let tiles): tiles
                case .collapsed(let tile): [tile]
            }
        }
    }

    private struct Rule {
        let geometry: TreeGeometry
        let below: CGSize
        let minSize: (UInt32) -> CGSize?

        func visit(_ node: FrozenTreeNode) -> Outcome {
            switch node {
                case .desktop:
                    return .open([])
                case .window(let window):
                    guard let rect = geometry.windows[window.id]?.physical, isTooSmall(rect, minSize(window.id)) else { return .open([]) }
                    return .collapsed(CollapsedTile(kind: .icon(windowId: window.id), rect: rect, target: .window(window.id), windowIds: [window.id]))
                case .container(let container):
                    guard let key = container.key, let rect = geometry.frames[key]?.physical else { return .open([]) }
                    if isSingleTile(container) {
                        let ids = windowIds(node)
                        let shown = container.mostRecentChildIndex.flatMap { container.children.getOrNil(atIndex: $0) }.map(windowIds)?.first ?? ids.first
                        guard let shown, isTooSmall(rect, largest(ids.compactMap(minSize))) else { return .open([]) }
                        return .collapsed(CollapsedTile(kind: .icon(windowId: shown), rect: rect, target: .container(key), windowIds: ids))
                    }
                    let outcomes = container.children.map(visit)
                    let collapsed = outcomes.compactMap { outcome -> CollapsedTile? in if case .collapsed(let tile) = outcome { tile } else { nil } }
                    guard !collapsed.isEmpty, collapsed.count == outcomes.count else { return .open(outcomes.flatMap(\.tiles)) }
                    let nested = collapsed.flatMap { tile -> [Rect] in if case .group(let lines) = tile.kind { lines } else { [] } }
                    return .collapsed(CollapsedTile(
                        kind: .group(lines: gaps(container, rect) + nested),
                        rect: rect,
                        target: .container(key),
                        windowIds: collapsed.flatMap(\.windowIds),
                    ))
            }
        }

        private func isTooSmall(_ rect: Rect, _ min: CGSize?) -> Bool {
            if rect.width < below.width || rect.height < below.height { return true }
            guard let min else { return false }
            return rect.width < min.width - minSizeTolerance || rect.height < min.height - minSizeTolerance
        }

        private func largest(_ sizes: [CGSize]) -> CGSize? {
            sizes.reduce(nil as CGSize?) { acc, size in CGSize(width: max(acc?.width ?? 0, size.width), height: max(acc?.height ?? 0, size.height)) }
        }

        private func windowIds(_ node: FrozenTreeNode) -> [UInt32] {
            switch node {
                case .window(let window): [window.id]
                case .container(let container): container.children.flatMap(windowIds)
                case .desktop: []
            }
        }

        private func rect(of node: FrozenTreeNode) -> Rect? {
            switch node {
                case .window(let window): geometry.windows[window.id]?.physical
                case .container(let container): container.key.flatMap { geometry.frames[$0]?.physical }
                case .desktop(let desktop): desktop.key.flatMap { geometry.frames[$0]?.physical }
            }
        }

        /// The strip between each pair of adjacent children, as `Seams` finds it
        private func gaps(_ container: FrozenContainer, _ bounds: Rect) -> [Rect] {
            let rects = container.children.map(rect(of:))
            return zip(rects, rects.dropFirst()).compactMap { a, b in
                guard let a, let b else { return nil }
                return switch container.orientation {
                    case .h: Rect(topLeftX: a.maxX, topLeftY: bounds.minY, width: b.minX - a.maxX, height: bounds.height)
                    case .v: Rect(topLeftX: bounds.minX, topLeftY: a.maxY, width: bounds.width, height: b.minY - a.maxY)
                }
            }
        }
    }
}

extension Workspace {
    /// What collapses under the camera now. A camera on a float, a lone window or the Desktop collapses nothing
    @MainActor var collapsedTiles: [CollapsedTile] {
        collapsedTiles(using: layoutGeometry)
    }

    /// Reuses a caller-computed `TreeGeometry` so hot paths (`windowsToPark`) avoid laying out the tree twice
    @MainActor func collapsedTiles(using geometry: TreeGeometry) -> [CollapsedTile] {
        guard cameraNode is TilingContainer else { return [] }
        let cache = MinSizeCache.shared
        return CollapseRule.tiles(FrozenTreeNode(cameraNode), geometry: geometry, below: config.collapse.below) { id in
            Window.get(byId: id).flatMap(cache.minSize(of:))
        }
    }

    /// Parked like off-camera windows; their tiles stand in for them
    @MainActor var collapsedWindows: [Window] {
        collapsedWindows(using: layoutGeometry)
    }

    @MainActor func collapsedWindows(using geometry: TreeGeometry) -> [Window] {
        collapsedTiles(using: geometry).flatMap(\.windowIds).compactMap { Window.get(byId: $0) }
    }
}
