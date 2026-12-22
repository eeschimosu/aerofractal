import AppKit
import Common

struct SplitFinderCommand: Command {
    let args: SplitFinderCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    /// Opens a Finder window on the home folder; it docks on the right of the focused docked window (the most recent
    /// docked one when a float has focus), or at the right screen edge when nothing is docked
    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        guard let target = args.resolveTargetOrReportError(env, io) else { return .fail }
        let workspace = target.workspace
        let focused = target.windowOrNil.flatMap { $0.parent is TilingContainer ? $0 : nil }
        let beside = focused ?? workspace.rootTilingContainer.mostRecentDockedWindowRecursive
        SplitFinderIntent.shared.arm(beside: beside?.windowId, workspace: workspace)
        openFinderWindow()
        return .succ
    }
}

/// `split-finder`'s pending intent: one optional value with a deadline, cleared on use
@MainActor
final class SplitFinderIntent {
    static let shared = SplitFinderIntent()
    static let lifetime: Duration = .seconds(3)
    static let finderBundleId = "com.apple.finder"

    private struct Pending {
        let besideWindowId: UInt32?
        weak var workspace: Workspace?
        let bundleId: String
        let deadline: ContinuousClock.Instant
    }

    private var pending: Pending? = nil
    private let now: @MainActor () -> ContinuousClock.Instant

    init(now: @escaping @MainActor () -> ContinuousClock.Instant = { .now }) {
        self.now = now
    }

    func arm(beside windowId: UInt32?, workspace: Workspace, bundleId: String = finderBundleId) {
        pending = Pending(besideWindowId: windowId, workspace: workspace, bundleId: bundleId, deadline: now() + Self.lifetime)
    }

    /// Every newly detected window passes here. The first one of the intent's app before the deadline docks with the
    /// window-edge plan (`.split` on the right), or with the screen-edge plan when the target is no longer docked
    @discardableResult
    func windowDetected(_ window: Window) -> Bool {
        guard let pending = take(for: window) else { return false }
        dock(window, pending)
        return true
    }

    /// Every focus change passes here. Finder raises its open window on the home folder instead of making a new one,
    /// so a window of the intent's app that gets focus before the deadline also ends the intent: a float docks like a
    /// new window, a docked one stays where it is. A guaranteed new window needs an Apple Event (Automation prompt)
    @discardableResult
    func windowFocused(_ window: Window) -> Bool {
        guard let pending = take(for: window) else { return false }
        guard window.parent is Desktop else { return false }
        dock(window, pending)
        return true
    }

    /// The pending intent if `window` is of its app and the deadline holds, cleared. An expired intent is cleared too
    private func take(for window: Window) -> Pending? {
        guard let pending else { return nil }
        if now() > pending.deadline {
            self.pending = nil
            return nil
        }
        guard window.app.rawAppBundleId == pending.bundleId else { return nil }
        self.pending = nil
        return pending
    }

    private func dock(_ window: Window, _ pending: Pending) {
        guard let workspace = pending.workspace ?? window.nodeWorkspace else { return }
        let beside = pending.besideWindowId.flatMap { Window.get(byId: $0) }.flatMap { $0.parent is TilingContainer ? $0 : nil }
        let zone: DropZone = beside.map { .split(target: .window($0.windowId), side: .right) } ?? .dockRoot(side: .right)
        applyDrop(zone, window: window, workspace: workspace, floatFrame: nil)
    }
}

/// `open -a Finder ~` through NSWorkspace, never a shell. Without `-n`: Finder doesn't forbid a second instance, and a
/// second Finder process would draw a second desktop
@MainActor
private func openFinderWindow() {
    if isUnitTest { return }
    let finder = URL(filePath: "/System/Library/CoreServices/Finder.app")
    NSWorkspace.shared.open([FileManager.default.homeDirectoryForCurrentUser], withApplicationAt: finder, configuration: NSWorkspace.OpenConfiguration())
}
