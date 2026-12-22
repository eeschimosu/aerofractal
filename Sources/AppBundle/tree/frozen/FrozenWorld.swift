import AppKit
import Common
import CryptoKit
import os

let arrangementLog = Logger(subsystem: aeroSpaceAppId, category: "arrangement")

struct FrozenWorld {
    let workspaces: [FrozenWorkspace]
    let monitors: [FrozenMonitor]
    let windowIds: Set<UInt32>
}

func collectAllWindowIdsRecursive(_ node: TreeNode) -> [UInt32] {
    if let window = node as? Window { return [window.windowId] }
    var result = [UInt32]()
    for child in node.children {
        result += collectAllWindowIdsRecursive(child)
    }
    return result
}

/// One display's arrangement as it survives a restart (plan §7): the tree with the Desktop, the float placements and
/// the tab groups, docked or floating (plan v0.5).
/// The Desktop always comes back shown, so a hidden one is not stored. Windows carry their bundle id and a title hash
/// for the fallback match
struct FrozenWorkspaceArrangement: Codable, Equatable, Sendable {
    /// Entries for displays not seen for this long are dropped at load
    static let retention: TimeInterval = 90 * 24 * 60 * 60

    let root: SavedContainer
    /// Seconds since 1970 of the last save while the display was connected
    let savedAt: Double

    @MainActor init(_ workspace: Workspace, titleHashes: [UInt32: String], savedAt: Date = Date()) {
        self.savedAt = savedAt.timeIntervalSince1970
        let bundleIds = Dictionary(
            workspace.allLeafWindowsRecursive.compactMap { window in window.app.rawAppBundleId.map { (window.windowId, $0) } },
            uniquingKeysWith: { first, _ in first },
        )
        let info = { (id: UInt32) in (bundleIds[id], titleHashes[id]) }
        root = SavedContainer(FrozenContainer(workspace.rootTilingContainer), info)
    }

    var windows: [SavedWindow] { root.windows }
}

indirect enum SavedNode: Codable, Equatable, Sendable {
    case container(SavedContainer)
    case window(SavedWindow)
    case desktop(SavedDesktop)

    fileprivate var windows: [SavedWindow] {
        switch self {
            case .container(let c): c.windows
            case .window(let w): [w]
            case .desktop(let d): d.windows
        }
    }
}

struct SavedContainer: Codable, Equatable, Sendable {
    let children: [SavedNode]
    /// `Layout.rawValue`; anything else restores as `.tiles`
    let layout: String
    let orientation: String
    let weight: Double
    /// Floating groups only: fractions of the Desktop, strip included
    let placement: [Double]?
    /// Tab groups only: the window id of the active tab
    let active: UInt32?

    fileprivate init(_ frozen: FrozenContainer, _ info: (UInt32) -> (String?, String?)) {
        children = frozen.children.map { child in
            switch child {
                case .container(let c): .container(SavedContainer(c, info))
                case .window(let w): .window(SavedWindow(w, info))
                case .desktop(let d): .desktop(SavedDesktop(d, info))
            }
        }
        layout = frozen.layout.rawValue
        orientation = frozen.orientation == .h ? "h" : "v"
        weight = frozen.weight
        placement = frozen.placement?.saved
        active = frozen.layout == .tabs ? frozen.mostRecentChildIndex.flatMap { frozen.children.getOrNil(atIndex: $0)?.windowIds.first } : nil
    }

    fileprivate var windows: [SavedWindow] { children.flatMap(\.windows) }
    fileprivate var floatPlacement: FloatPlacement? { placement.flatMap(FloatPlacement.init(saved:)) }

    @MainActor fileprivate func restoreActiveTab(_ matched: [UInt32: Window]) {
        guard let active, let window = matched[active], let tab = window.parentsWithSelf.first(where: { $0.tabGroup != nil }) else { return }
        tab.markAsMostRecentChild()
    }

    fileprivate var parsedOrientation: Orientation { orientation == "v" ? .v : .h }
    fileprivate var parsedLayout: Layout { Layout(rawValue: layout) ?? .tiles }
}

struct SavedDesktop: Codable, Equatable, Sendable {
    let weight: Double
    let floats: [SavedWindow]
    /// Floating tab groups. Absent in files written before v0.5
    let groups: [SavedContainer]?

    fileprivate init(_ frozen: FrozenDesktop, _ info: (UInt32) -> (String?, String?)) {
        weight = frozen.weight
        floats = frozen.floats.map { SavedWindow($0, info) }
        groups = frozen.groups.isEmpty ? nil : frozen.groups.map { SavedContainer($0, info) }
    }

    fileprivate var windows: [SavedWindow] { floats + (groups ?? []).flatMap(\.windows) }
}

struct SavedWindow: Codable, Equatable, Sendable {
    let id: UInt32
    let bundleId: String?
    /// `titleHash(_:)`. Titles name documents, mail subjects and URLs, so they never reach the file
    let titleHash: String?
    let weight: Double
    /// Floats only: fractions of the Desktop (plan §2.2)
    let placement: [Double]?

    fileprivate init(_ frozen: FrozenWindow, _ info: (UInt32) -> (String?, String?)) {
        id = frozen.id
        (bundleId, titleHash) = info(frozen.id)
        weight = frozen.weight
        placement = frozen.placement?.saved
    }

    fileprivate var floatPlacement: FloatPlacement? { placement.flatMap(FloatPlacement.init(saved:)) }
}

extension FloatPlacement {
    fileprivate var saved: [Double] { [x, y, width, height] }

    fileprivate init?(saved: [Double]) {
        guard saved.count == 4 else { return nil }
        self.init(x: saved[0], y: saved[1], width: saved[2], height: saved[3])
    }
}

struct LiveWindow {
    let window: Window
    let bundleId: String?
    let titleHash: String?
}

/// The first 16 bytes of SHA-256, in hex. Nil for an empty title, which identifies nothing
func titleHash(_ title: String) -> String? {
    if title.isEmpty { return nil }
    return SHA256.hash(data: Data(title.utf8)).prefix(16).map { byte in
        let hex = String(byte, radix: 16)
        return hex.count == 1 ? "0" + hex : hex
    }.joined()
}

/// Window ids first: they survive a WM restart while the apps keep running. An id counts only when the bundle id agrees
/// too, because ids are reused after a reboot. Then a bundle id + title hash pair that is unique among the saved windows
/// and among the live ones (plan §7)
func matchSavedWindows(_ saved: [SavedWindow], _ live: [LiveWindow]) -> [UInt32: Window] {
    var result: [UInt32: Window] = [:]
    var taken = Set<UInt32>()
    let liveById = Dictionary(live.map { ($0.window.windowId, $0) }, uniquingKeysWith: { first, _ in first })
    for window in saved {
        guard let match = liveById[window.id], !taken.contains(window.id) else { continue }
        if let savedBundle = window.bundleId, let liveBundle = match.bundleId, savedBundle != liveBundle { continue }
        result[window.id] = match.window
        taken.insert(window.id)
    }

    struct Pair: Hashable {
        let bundleId: String
        let titleHash: String
    }
    func pair(_ bundleId: String?, _ titleHash: String?) -> Pair? {
        guard let bundleId, let titleHash else { return nil }
        return Pair(bundleId: bundleId, titleHash: titleHash)
    }
    let savedByPair = Dictionary(grouping: saved.filter { result[$0.id] == nil }) { pair($0.bundleId, $0.titleHash) }
    let liveByPair = Dictionary(grouping: live.filter { !taken.contains($0.window.windowId) }) { pair($0.bundleId, $0.titleHash) }
    for (key, windows) in savedByPair {
        guard key != nil, let window = windows.singleOrNil(), let match = liveByPair[key]?.singleOrNil() else { continue }
        result[window.id] = match.window
    }
    return result
}

/// Rebuilds `workspace`'s tree from `saved`, with the Desktop shown. Saved windows without a match are skipped, and
/// normalization drops the containers they leave empty. Live windows that match nothing stay floats on the Desktop, at
/// their frames
@MainActor
func restoreArrangement(_ saved: FrozenWorkspaceArrangement, on workspace: Workspace, _ matched: [UInt32: Window]) {
    let desktop = workspace.desktop
    let restoredIds = Set(matched.values.map(\.windowId))
    let keepFrames = desktop.floats.filter { !restoredIds.contains($0.windowId) }.map { ($0, $0.lastAppliedLayoutPhysicalRect) }

    let oldRoot = workspace.rootTilingContainer
    oldRoot.unbindFromParent()
    let root = TilingContainer(parent: workspace, adaptiveWeight: 1, saved.root.parsedOrientation, saved.root.parsedLayout, index: INDEX_BIND_LAST)
    restoreChildren(saved.root.children, into: root, desktop, matched)
    if desktop.nodeWorkspace !== workspace || desktop.isHidden {
        desktop.bind(to: root, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
    }
    for window in oldRoot.dockedWindowsRecursive {
        window.bindAsFloat(to: workspace, at: window.lastAppliedLayoutPhysicalRect)
    }
    for (window, rect) in keepFrames where window.parent === desktop {
        window.placeFloat(at: rect)
    }
}

@MainActor
private func restoreChildren(_ children: [SavedNode], into container: TilingContainer, _ desktop: Desktop, _ matched: [UInt32: Window]) {
    for child in children {
        switch child {
            case .window(let w):
                matched[w.id]?.bind(to: container, adaptiveWeight: w.weight, index: INDEX_BIND_LAST)
            case .container(let c):
                let nested = TilingContainer(parent: container, adaptiveWeight: c.weight, c.parsedOrientation, c.parsedLayout, index: INDEX_BIND_LAST)
                restoreChildren(c.children, into: nested, desktop, matched)
                c.restoreActiveTab(matched)
            case .desktop(let d):
                desktop.bind(to: container, adaptiveWeight: d.weight, index: INDEX_BIND_LAST)
                restoreFloats(d.floats, desktop, matched)
                for saved in d.groups ?? [] {
                    // Normalization dissolves a group left with one matched tab and drops an empty one
                    let group = TilingContainer(parent: desktop, adaptiveWeight: WEIGHT_AUTO, saved.parsedOrientation, .tabs, index: INDEX_BIND_LAST)
                    group.floatPlacement = saved.floatPlacement
                    restoreChildren(saved.children, into: group, desktop, matched)
                    saved.restoreActiveTab(matched)
                }
        }
    }
}

@MainActor
private func restoreFloats(_ floats: [SavedWindow], _ desktop: Desktop, _ matched: [UInt32: Window]) {
    for float in floats {
        guard let window = matched[float.id] else { continue }
        window.bind(to: desktop, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
        window.floatPlacement = float.floatPlacement
        window.floatReadBackSize = nil
        window.lastAppliedLayoutPhysicalRect = nil
        window.lastAppliedLayoutVirtualRect = nil
    }
}

/// Writes each display's arrangement 2 s after the last layout and at quit, and restores them at startup (plan §7)
@MainActor
final class ArrangementStore {
    static let shared = ArrangementStore { isUnitTest ? nil : StateStore.shared }

    private let stateStore: @MainActor () -> StateStore?
    private let displayKey: @MainActor (any Monitor) -> String?
    private let debounce: Duration
    /// Arrangements of displays that are not connected stay in the file, until `FrozenWorkspaceArrangement.retention`
    private var known: [String: FrozenWorkspaceArrangement] = [:]
    private var titleHashes: [UInt32: String] = [:]
    private var pending: [String: FrozenWorkspaceArrangement]? = nil
    private var saveTask: Task<(), any Error>? = nil

    init(
        displayKey: @escaping @MainActor (any Monitor) -> String? = displayUuid,
        debounce: Duration = .seconds(2),
        _ stateStore: @escaping @MainActor () -> StateStore?,
    ) {
        self.stateStore = stateStore
        self.displayKey = displayKey
        self.debounce = debounce
    }

    /// Before the first layout. No saved arrangement, or an unknown display, changes nothing
    func restore(monitors: [any Monitor] = monitors) async throws {
        guard let stored = stateStore()?.state.arrangements, !stored.isEmpty else { return }
        let saved = stored.filter { Date().timeIntervalSince1970 - $0.value.savedAt < FrozenWorkspaceArrangement.retention }
        known = saved
        let targets = monitors.compactMap { monitor in
            displayKey(monitor).flatMap { saved[$0] }.map { (monitor.activeWorkspace, $0) }
        }
        if targets.isEmpty { return }
        var live: [LiveWindow] = []
        for window in Workspace.all.flatMap({ ($0.existingDesktop?.floatWindowsRecursive ?? []) + $0.rootTilingContainer.dockedWindowsRecursive }) {
            let hash = titleHash(try await window.getTitle(.cancellable))
            titleHashes[window.windowId] = hash
            live.append(LiveWindow(window: window, bundleId: window.app.rawAppBundleId, titleHash: hash))
        }
        // A window can be in two entries: an unplugged display's entry keeps the windows that moved on. The newest wins
        var owner: [UInt32: (savedAt: Double, target: Int)] = [:]
        for (index, (_, arrangement)) in targets.enumerated() {
            for window in arrangement.windows where owner[window.id].map({ arrangement.savedAt > $0.savedAt }) ?? true {
                owner[window.id] = (arrangement.savedAt, index)
            }
        }
        let owned = targets.enumerated().flatMap { index, target in target.1.windows.filter { owner[$0.id]?.target == index } }
        let matched = matchSavedWindows(owned, live)
        for (index, (workspace, arrangement)) in targets.enumerated() {
            restoreArrangement(arrangement, on: workspace, matched.filter { owner[$0.key]?.target == index })
        }
    }

    func scheduleSave(monitors: [any Monitor] = monitors) {
        guard stateStore() != nil else { return }
        pending = snapshot(monitors)
        saveTask?.cancel()
        saveTask = Task.startUnstructured { @MainActor [debounce] in
            try await Task.sleep(for: debounce)
            try await self.refreshTitleHashes()
            self.pending = self.snapshot(monitors)
            self.flush()
        }
    }

    /// Quit, before `StateStore.flush`: hands over the arrangements of the last layout without walking the tree
    func flush() {
        guard let pending else { return }
        stateStore()?.update { $0.arrangements = pending }
        self.pending = nil
    }

    private func snapshot(_ monitors: [any Monitor]) -> [String: FrozenWorkspaceArrangement] {
        for monitor in monitors {
            guard let key = displayKey(monitor) else { continue }
            known[key] = FrozenWorkspaceArrangement(monitor.activeWorkspace, titleHashes: titleHashes)
        }
        return known
    }

    private func refreshTitleHashes() async throws {
        var fresh: [UInt32: String] = [:]
        for window in Workspace.all.flatMap(\.allLeafWindowsRecursive) {
            fresh[window.windowId] = titleHash(try await window.getTitle(.cancellable))
        }
        titleHashes = fresh
    }
}

@MainActor
func displayUuid(_ monitor: any Monitor) -> String? {
    if isUnitTest { return monitor.name }
    guard let screen = NSScreen.screens.getOrNil(atIndex: monitor.monitorAppKitNsScreenScreensId - 1),
          let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
          let uuid = unsafe CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
    else { return nil }
    return CFUUIDCreateString(nil, uuid) as String
}
