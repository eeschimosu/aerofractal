import AppKit
import Common

public final class TrayMenuModel: ObservableObject {
    @MainActor public static let shared = TrayMenuModel()

    private init() {}

    /// The active mode's name, or empty in the main mode
    @Published var trayText: String = ""
    /// Is "layouting" enabled
    @Published var isEnabled: Bool = true
    @Published var lastReloadConfigContainedWarnings: Bool = false
    @Published var axPermissionStatus: AxPermissionStatus = .waitingWithPrompt
    @Published var isScreenRecordingGranted: Bool = false
    /// The "In:" header: what the camera of the focused display shows
    @Published var spaceName: String = "Everything"
    /// The focused display's 9 saved views
    @Published var savedViews: [SavedViewSlot] = viewSlots.map { SavedViewSlot(slot: $0, isSaved: false, isCurrent: false) }
}

enum AxPermissionStatus: Equatable {
    case granted
    case waiting
    case waitingWithPrompt
}

struct SavedViewSlot: Equatable {
    let slot: Int
    let isSaved: Bool
    /// The view resolves to the node the camera is on now
    let isCurrent: Bool
}

@MainActor func updateTrayText() {
    TrayMenuModel.shared.trayText = activeMode?.takeIf { $0 != mainModeId }?.uppercased() ?? ""
}

/// "Everything", "Frame" for a rect camera, "Desktop", the app of the window the camera is on, or "<app> + N" for a
/// space of N + 1 windows,
/// named after its focused (else most recent) window
@MainActor func spaceName(of workspace: Workspace) -> String {
    if workspace.cameraRect != nil { return "Frame" }
    guard let camera = workspace.cameraRoot else { return "Everything" }
    if camera is Desktop { return "Desktop" }
    let windows = camera.allLeafWindowsRecursive
    let named = focus.windowOrNil.flatMap { focused in windows.contains { $0 === focused } ? focused : nil } ?? camera.mostRecentWindowRecursive
    let app = named.flatMap { $0.app.name ?? $0.app.rawAppBundleId } ?? "Window"
    return windows.count > 1 ? "\(app) + \(windows.count - 1)" : app
}

@MainActor func savedViewSlots(of workspace: Workspace, views: [String: [String: SavedView]]) -> [SavedViewSlot] {
    let saved = viewDisplayKey(workspace).flatMap { views[$0] } ?? [:]
    let camera = workspace.cameraRoot ?? workspace.rootTilingContainer
    return viewSlots.map { slot in
        let view = saved[String(slot)]
        let isCurrent = view.map { view in
            if let rect = view.path.last?.rect { return rect == workspace.cameraRect }
            return workspace.cameraRect == nil && workspace.resolve(path: view.path) === camera
        }
        return SavedViewSlot(slot: slot, isSaved: view != nil, isCurrent: isCurrent ?? false)
    }
}
