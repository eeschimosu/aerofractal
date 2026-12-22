import Common
import CoreGraphics

/// What the camera shows, named by window ids so an entry survives flattening, or a rect camera. Codable for saved
/// views; each case is one `kind`
enum CameraAnchor: Equatable, Codable {
    /// The whole workspace
    case everything
    /// The lowest common ancestor of these windows
    case windows([UInt32])
    /// The Desktop, which its floats can't name: one float resolves to itself, none to the root
    case desktop
    /// A rect camera (framing, pinch): fractions of the root layout. It names no node, so it always applies
    case rect(CGRect)

    private enum CodingKeys: String, CodingKey { case kind, windowIds, rect }
    private enum Kind: String, Codable { case everything, windows, desktop, rect }

    var rect: CGRect? {
        if case .rect(let rect) = self { rect } else { nil }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
            case .everything: self = .everything
            case .windows: self = .windows(try container.decode([UInt32].self, forKey: .windowIds))
            case .desktop: self = .desktop
            case .rect: self = .rect(try container.decode(CGRect.self, forKey: .rect))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
            case .everything: try container.encode(Kind.everything, forKey: .kind)
            case .windows(let ids):
                try container.encode(Kind.windows, forKey: .kind)
                try container.encode(ids, forKey: .windowIds)
            case .desktop: try container.encode(Kind.desktop, forKey: .kind)
            case .rect(let rect):
                try container.encode(Kind.rect, forKey: .kind)
                try container.encode(rect, forKey: .rect)
        }
    }
}

struct CameraHistory {
    static let capacity = 32
    private(set) var entries: [CameraAnchor] = []
    private(set) var index = -1

    var current: CameraAnchor? { entries.getOrNil(atIndex: index) }

    mutating func push(_ anchor: CameraAnchor) {
        entries.removeSubrange((index + 1)...)
        entries.append(anchor)
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        index = entries.count - 1
    }

    mutating func step(_ offset: Int) -> CameraAnchor? {
        guard entries.indices.contains(index + offset) else { return nil }
        index += offset
        return entries[index]
    }
}

extension Workspace {
    @MainActor var cameraAnchor: CameraAnchor {
        if let cameraRect { return .rect(cameraRect) }
        return anchor(of: cameraRoot)
    }

    /// The camera node and its ancestors below the root, outermost first. A saved view keeps the whole path, so a
    /// camera node that is gone falls back to its nearest surviving ancestor. A rect camera is its rect alone
    @MainActor var cameraAnchorPath: [CameraAnchor] {
        if let cameraRect { return [.rect(cameraRect)] }
        guard let cameraRoot else { return [.everything] }
        let root = rootTilingContainer
        let path = cameraRoot.parentsWithSelf.prefix { $0 !== root }
        return path.reversed().map(anchor(of:))
    }

    @MainActor private func anchor(of node: TreeNode?) -> CameraAnchor {
        guard let node else { return .everything }
        if node is Desktop { return .desktop }
        return .windows(node.allLeafWindowsRecursive.map(\.windowId).sorted())
    }

    /// Lowest common ancestor of the anchor's windows that still live in this workspace's tiling tree.
    /// `nil` means the whole workspace
    @MainActor func resolve(_ anchor: CameraAnchor) -> TreeNode? {
        let node = resolveOrNil(anchor, widen: false)
        return node === rootTilingContainer ? nil : node
    }

    /// The deepest anchor of `path` that still resolves: `rootTilingContainer` for the whole workspace, nil when
    /// nothing of the path is left. An anchor that lost some of its windows widens back to the largest node holding
    /// only its windows, the nearest surviving ancestor of the node it named
    @MainActor func resolve(path: [CameraAnchor]) -> TreeNode? {
        path.reversed().lazy.compactMap { self.resolveOrNil($0, widen: true) }.first
    }

    @MainActor private func resolveOrNil(_ anchor: CameraAnchor, widen: Bool) -> TreeNode? {
        let root = rootTilingContainer
        switch anchor {
            case .everything: return root
            case .rect: return nil
            case .desktop: return existingDesktop.flatMap { $0.isHidden ? nil : $0 }
            case .windows(let ids):
                let paths = ids.compactMap { Window.get(byId: $0)?.parentsWithSelf }.filter { path in path.contains { $0 === root } }
                guard let first = paths.first else { return nil }
                guard var lca = first.first(where: { node in paths.allSatisfy { path in path.contains { $0 === node } } }) else { return nil }
                if !widen || paths.count == ids.count { return lca }
                let named = Set(ids)
                while lca !== root, let parent = lca.parent, parent.allLeafWindowsRecursive.allSatisfy({ named.contains($0.windowId) }) {
                    lca = parent
                }
                return lca
        }
    }

    /// Moves the camera to `anchor`: its rect, or the node it resolves to
    @MainActor func applyCamera(_ anchor: CameraAnchor) {
        if let rect = anchor.rect {
            setCamera(rect: rect)
        } else {
            setCamera(resolve(anchor))
        }
    }

    /// Moves the camera to a saved view's path: a rect camera comes back as the same rect, a node path as its deepest
    /// surviving node. False: nothing of the path is left, and the camera stays
    @MainActor func applyCamera(path: [CameraAnchor]) -> Bool {
        if let last = path.last, last.rect != nil {
            applyCamera(last)
            return true
        }
        guard let node = resolve(path: path) else { return false }
        setCamera(node)
        return true
    }

    /// Compares resolved nodes, not IDs: a stale entry that still resolves to the current camera is not a new entry
    @MainActor private func recordCamera() {
        if let current = cameraHistory.current, isCamera(current) { return }
        cameraHistory.push(cameraAnchor)
    }

    @MainActor private func isCamera(_ anchor: CameraAnchor) -> Bool {
        if let rect = anchor.rect { return rect == cameraRect }
        return cameraRect == nil && resolve(anchor) === cameraRoot
    }

    /// Records the camera before and after `change`; auto-widen alone never pushes
    @MainActor func changeCameraWithHistory(_ change: () -> Bool) -> Bool {
        recordCamera()
        let result = change()
        recordCamera()
        return result
    }

    @MainActor func stepCameraHistory(_ offset: Int) -> Bool {
        recordCamera()
        guard let anchor = cameraHistory.step(offset) else { return false }
        applyCamera(anchor)
        focusInsideCamera()
        return true
    }
}
