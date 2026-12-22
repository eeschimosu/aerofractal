import AppKit
import Common

open class Window: TreeNode, Hashable {
    let windowId: UInt32
    let app: any AbstractApp
    var lastFloatingSize: CGSize?
    var layoutReason: LayoutReason = .standard
    /// Written when the window binds to the Desktop and when the user moves or resizes it. Never written by layout
    var floatPlacement: FloatPlacement? = nil
    /// The size the app kept when it refused the placement's size (its minimum). The float is drawn at this size, pushed
    /// inside the Desktop, and keeps its placement. Cleared when the placement is rewritten
    var floatReadBackSize: CGSize? = nil

    @MainActor
    init(id: UInt32, _ app: any AbstractApp, lastFloatingSize: CGSize?, parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) {
        self.windowId = id
        self.app = app
        self.lastFloatingSize = lastFloatingSize
        super.init(parent: parent, adaptiveWeight: adaptiveWeight, index: index)
    }

    @MainActor static func get(byId windowId: UInt32) -> Window? { // todo make non optional
        isUnitTest
            ? Workspace.all.flatMap { $0.allLeafWindowsRecursive }.first(where: { $0.windowId == windowId })
            : MacWindow.allWindowsMap[windowId]
    }

    @MainActor
    func closeAxWindow() { die("Not implemented") }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(windowId)
    }

    func getAxSize(_ cm: CancellationMode) async throws -> CGSize? { die("Not implemented") }
    func getTitle(_ cm: CancellationMode) async throws -> String { die("Not implemented") }
    func isMacosFullscreen(_ cm: CancellationMode) async throws -> Bool { false }
    func isMacosMinimized(_ cm: CancellationMode) async throws -> Bool { false } // todo replace with enum MacOsWindowNativeState { normal, fullscreen, invisible }
    var isHiddenInCorner: Bool { die("Not implemented") }
    @MainActor func nativeFocus() { die("Not implemented") }
    func getAxRect(_ cm: CancellationMode) async throws -> Rect? { die("Not implemented") }
    func getCenter(_ cm: CancellationMode) async throws -> CGPoint? { try await getAxRect(cm)?.center }

    func setAxFrame(_ topLeft: CGPoint?, _ size: CGSize?) { die("Not implemented") }
}

enum LayoutReason: Equatable {
    case standard
    /// Reason for the cur temp layout is macOS native fullscreen, minimize, or hide. `slot`: where it goes back
    case macos(prevParentKind: NonLeafTreeNodeKind, slot: RestoreSlot?)
}

extension Window {
    var isFloating: Bool { // todo drop. It will be a source of bugs when sticky is introduced
        switch windowParentCases {
            case .desktop: true
            case .macosFullscreenWindowsContainer: false
            case .macosHiddenAppsWindowsContainer: false
            case .macosMinimizedWindowsContainer: false
            case .macosPopupWindowsContainer: false
            case .tilingContainer: false
            case .unbound: false
        }
    }

    func asMacWindow() -> MacWindow { self as! MacWindow }
}

/// Floats and floating groups alike: a node on the Desktop with a placement (plan §2.2, v0.5 groups)
extension TreeNode {
    var nodeFloatPlacement: FloatPlacement? {
        get { (self as? Window)?.floatPlacement ?? (self as? TilingContainer)?.floatPlacement }
        set {
            if let window = self as? Window { window.floatPlacement = newValue }
            if let group = self as? TilingContainer { group.floatPlacement = newValue }
        }
    }

    /// Binds to the workspace's Desktop at `rect`, the node's current frame. Nil: layout adopts a window's frame
    @discardableResult
    @MainActor
    func bindAsFloat(to workspace: Workspace, at rect: Rect?) -> BindingData? {
        let result = bind(to: workspace.desktop, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
        placeFloat(at: rect)
        return result
    }

    /// Re-fractions the placement from `rect`, where the node already stands, so layout leaves it alone.
    /// Nil clears the placement: the next layout adopts a window's frame
    @MainActor
    func placeFloat(at rect: Rect?) {
        guard let desktop = parent as? Desktop else { return }
        (self as? Window)?.floatReadBackSize = nil
        guard let rect, let desktopRect = desktop.placementRect else {
            nodeFloatPlacement = nil
            lastAppliedLayoutPhysicalRect = nil
            lastAppliedLayoutVirtualRect = nil
            return
        }
        nodeFloatPlacement = FloatPlacement(rect, in: desktopRect)
        lastAppliedLayoutPhysicalRect = rect
        lastAppliedLayoutVirtualRect = rect
    }
}
