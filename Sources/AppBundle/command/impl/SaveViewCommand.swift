import AppKit
import Common

/// One of the 9 views of a display: the camera's anchor path and the window focused then. Never a title
struct SavedView: Codable, Equatable {
    /// `Workspace.cameraAnchorPath`, outermost first
    let path: [CameraAnchor]
    /// The focused window: by id first (ids survive a WM restart while the apps keep running), then by bundle id + title hash
    let windowId: UInt32?
    let bundleId: String?
    /// `titleHash(_:)`
    let titleHash: String?
}

extension SavedView {
    /// Each display and each slot decodes on its own: a corrupt entry, or an anchor kind this build doesn't know (a
    /// newer build's view), drops only that entry, so the next write keeps every other view
    static func decodeEach<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, forKey key: Key) -> [String: [String: SavedView]] {
        let displays = (try? container.decodeIfPresent([String: Lenient<[String: Lenient<SavedView>]>].self, forKey: key)) ?? [:]
        return displays.compactMapValues { $0.value?.compactMapValues(\.value) }
    }
}

private struct Lenient<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: any Decoder) throws {
        value = try? T(from: decoder)
    }
}

struct SaveViewCommand: Command {
    let args: SaveViewCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        guard let display = viewDisplayKey(workspace) else {
            return .fail(io.err("The display of workspace \(workspace.name) has no UUID"))
        }
        let path = workspace.cameraAnchorPath
        let window = target.windowOrNil.flatMap { $0.nodeWorkspace === workspace ? $0 : nil }
        var hash: String? = nil
        if let window, let title = try? await window.getTitle(.cancellable) { hash = titleHash(title) }
        let view = SavedView(path: path, windowId: window?.windowId, bundleId: window?.app.rawAppBundleId, titleHash: hash)
        StateStore.shared.update { $0.views[display, default: [:]][String(args.slot.val)] = view }
        return .succ
    }
}

/// Views are kept per display UUID. Unit tests, whose points all map to one monitor, swap it
@MainActor var viewDisplayKey: @MainActor (Workspace) -> String? = { displayUuid($0.workspaceMonitor) }

/// The saved window if it is still in `workspace`'s layout: by id when the bundle id agrees too (ids are reused after
/// a reboot), else by a bundle id + title hash pair that only one window has
@MainActor
func liveWindow(of view: SavedView, in workspace: Workspace) async -> Window? {
    let candidates = workspace.rootTilingContainer.allLeafWindowsRecursive
    if let id = view.windowId, let window = candidates.first(where: { $0.windowId == id }), window.app.rawAppBundleId == view.bundleId {
        return window
    }
    guard let bundleId = view.bundleId, let hash = view.titleHash else { return nil }
    var matches: [Window] = []
    for window in candidates where window.app.rawAppBundleId == bundleId {
        if let title = try? await window.getTitle(.cancellable), titleHash(title) == hash { matches.append(window) }
    }
    return matches.singleOrNil()
}
