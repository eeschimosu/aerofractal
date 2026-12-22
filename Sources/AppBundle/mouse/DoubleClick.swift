import AppKit
import Common

/// What a double-click hit (plan §6)
enum DoubleClickTarget: Equatable {
    /// A managed window's title bar: `zoom-in --window`
    case window(UInt32)
    /// The Desktop's own surface, not a float on it: `zoom-in --desktop`
    case desktop
}

/// Double-clicks on a title bar or on the Desktop move the camera (plan §6). The monitor is passive: macOS still gets
/// the click, so `AppleActionOnDoubleClick = None` keeps it from also zooming the window (DEVELOPMENT.md)
@MainActor
final class DoubleClickMonitor {
    static let shared = DoubleClickMonitor()

    /// Same strip as the dock-drag gate: covers 28 pt title bars and unified toolbars
    static let titleBarHeight: CGFloat = 52

    /// AX role of the element at a point
    var roleAt: @MainActor (CGPoint) -> String? = axRoleAt
    private var monitor: Any?

    private init() {}

    func start() {
        if monitor != nil { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { event in
            guard event.clickCount == 2 else { return }
            let point = mouseLocation
            Task.startUnstructured { @MainActor in try await DoubleClickMonitor.shared.handle(at: point) }
        }
    }

    private func handle(at point: CGPoint) async throws {
        guard let token: RunSessionGuard = .isServerEnabled, let target = target(at: point) else { return }
        let args: ZoomInCmdArgs = switch target {
            case .window(let windowId): ZoomInCmdArgs(rawArgs: []).copy(\.window, true).copy(\.windowId, windowId)
            case .desktop: ZoomInCmdArgs(rawArgs: []).copy(\.desktop, true)
        }
        try await runLightSession(.globalObserver("doubleClick"), token) {
            _ = await ZoomInCommand(args: args).run(.defaultEnv)
        }
    }

    /// The topmost window under the point decides. A managed window counts in its top strip, unless the click is on a
    /// control there. With no window under the point, the Desktop counts where no float covers it
    func target(at point: CGPoint) -> DoubleClickTarget? {
        let workspace = point.monitorApproximation.activeWorkspace
        if let hit = MouseDownTracker.shared.windowUnder(point) {
            guard let window = Window.get(byId: hit.windowId), window.nodeWorkspace === workspace,
                  window.isFloating || window.parent is TilingContainer,
                  point.y - hit.frame.minY < Self.titleBarHeight,
                  !(roleAt(point).map(isControlRole) ?? false)
            else { return nil }
            return .window(window.windowId)
        }
        guard let desktop = workspace.existingDesktop, !desktop.isHidden, workspace.isInCamera(desktop) else { return nil }
        let geometry = workspace.layoutGeometry
        guard let rect = geometry.frame(of: desktop)?.physical, rect.contains(point) else { return nil }
        if desktop.floats.contains(where: { geometry.frame(of: $0)?.physical.contains(point) == true }) { return nil }
        return .desktop
    }
}

/// A double-click on these acts on the control, not on the title bar
private func isControlRole(_ role: String) -> Bool {
    [
        kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole, kAXMenuButtonRole, kAXTextFieldRole,
        kAXTextAreaRole, kAXComboBoxRole, kAXSliderRole, kAXIncrementorRole, kAXDisclosureTriangleRole, "AXTab", "AXLink",
        "AXSearchField", "AXSegmentedControl",
    ].contains(role)
}

@MainActor
private func axRoleAt(_ point: CGPoint) -> String? {
    var element: AXUIElement?
    guard unsafe AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &element) == .success,
          let element
    else { return nil }
    var role: CFTypeRef?
    guard unsafe AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success else { return nil }
    return role as? String
}
