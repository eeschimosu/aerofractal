import AppKit
import Common
import SwiftUI

public let preflightWindowId = "\(aeroSpaceAppName).preflight"

/// One macOS conflict or permission check shown in the Setup & Diagnostics window
public struct PreflightCheck: Identifiable, Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case ok
        case optional
        case actionNeeded
    }

    public let id: String
    public let title: String
    public let detail: String
    public let status: Status
    public let fixCommand: String?
    public let settingsPane: String?

    public init(
        id: String,
        title: String,
        detail: String,
        status: Status,
        fixCommand: String? = nil,
        settingsPane: String? = nil,
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.status = status
        self.fixCommand = fixCommand
        self.settingsPane = settingsPane
    }
}

/// Raw macOS defaults sampled for preflight diagnostics (injectable for unit tests)
public struct PreflightDefaultsSnapshot: Equatable, Sendable {
    public let appleActionOnDoubleClick: String?
    public let enableTilingByEdgeDrag: Bool?
    public let enableTopTilingByEdgeDrag: Bool?
    public let enableStandardClickToShowDesktop: Bool?
    public let stageManagerEnabled: Bool?
    public let symbolicHotkey61Enabled: Bool?

    public init(
        appleActionOnDoubleClick: String?,
        enableTilingByEdgeDrag: Bool?,
        enableTopTilingByEdgeDrag: Bool?,
        enableStandardClickToShowDesktop: Bool?,
        stageManagerEnabled: Bool?,
        symbolicHotkey61Enabled: Bool?,
    ) {
        self.appleActionOnDoubleClick = appleActionOnDoubleClick
        self.enableTilingByEdgeDrag = enableTilingByEdgeDrag
        self.enableTopTilingByEdgeDrag = enableTopTilingByEdgeDrag
        self.enableStandardClickToShowDesktop = enableStandardClickToShowDesktop
        self.stageManagerEnabled = stageManagerEnabled
        self.symbolicHotkey61Enabled = symbolicHotkey61Enabled
    }

    public static func live() -> PreflightDefaultsSnapshot {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain) ?? [:]
        let wm = UserDefaults.standard.persistentDomain(forName: "com.apple.WindowManager") ?? [:]
        let hotkeys = UserDefaults.standard.persistentDomain(forName: "com.apple.symbolichotkeys") ?? [:]
        let symbolicMap = hotkeys["AppleSymbolicHotKeys"] as? [String: Any]
        let key61 = symbolicMap?["61"] as? [String: Any]
        return PreflightDefaultsSnapshot(
            appleActionOnDoubleClick: global["AppleActionOnDoubleClick"] as? String,
            enableTilingByEdgeDrag: wm["EnableTilingByEdgeDrag"] as? Bool,
            enableTopTilingByEdgeDrag: wm["EnableTopTilingByEdgeDrag"] as? Bool,
            enableStandardClickToShowDesktop: wm["EnableStandardClickToShowDesktop"] as? Bool,
            stageManagerEnabled: wm["GloballyEnabled"] as? Bool,
            symbolicHotkey61Enabled: key61?["enabled"] as? Bool,
        )
    }
}

/// Pure evaluator turning permissions + macOS defaults into actionable preflight items
public enum PreflightEvaluator {
    public static let shellFixSnippet = """
        defaults write NSGlobalDomain AppleActionOnDoubleClick -string None
        defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false
        defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false
        defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
        defaults write com.apple.WindowManager GloballyEnabled -bool false
        defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 '<dict><key>enabled</key><false/></dict>'
        """

    public static let nixFixSnippet = """
        system.defaults = {
          NSGlobalDomain.AppleActionOnDoubleClick = "None";
          WindowManager = {
            EnableTilingByEdgeDrag = false;
            EnableTopTilingByEdgeDrag = false;
            EnableStandardClickToShowDesktop = false;
            GloballyEnabled = false;
          };
          CustomUserPreferences."com.apple.symbolichotkeys".AppleSymbolicHotKeys."61".enabled = false;
        };
        """

    public static func evaluate(
        accessibilityGranted: Bool,
        screenRecordingGranted: Bool,
        defaults: PreflightDefaultsSnapshot,
    ) -> [PreflightCheck] {
        var items: [PreflightCheck] = []

        items.append(PreflightCheck(
            id: "accessibility",
            title: "Accessibility permission",
            detail: accessibilityGranted
                ? "Granted. Window positioning, docking, seams, and gestures are ready."
                : "Required for moving windows, mouse docking, and trackpad gestures.",
            status: accessibilityGranted ? .ok : .actionNeeded,
            settingsPane: "Privacy_Accessibility",
        ))

        items.append(PreflightCheck(
            id: "screen-recording",
            title: "Screen Recording permission",
            detail: screenRecordingGranted
                ? "Granted. Windows glide as live snapshots during 460 ms camera motions."
                : "Optional. Without it, moving windows render as dominant-colour app icon tiles.",
            status: screenRecordingGranted ? .ok : .optional,
            settingsPane: "Privacy_ScreenCapture",
        ))

        let doubleClickOk = defaults.appleActionOnDoubleClick?.caseInsensitiveCompare("None") == .orderedSame
        items.append(PreflightCheck(
            id: "double-click",
            title: "Title-bar double-click",
            detail: doubleClickOk
                ? "macOS zoom-on-double-click is off. Double-clicking a title bar frames that window."
                : "macOS currently handles title-bar double-clicks (\(defaults.appleActionOnDoubleClick ?? "Maximize")). Set to None.",
            status: doubleClickOk ? .ok : .actionNeeded,
            fixCommand: "defaults write NSGlobalDomain AppleActionOnDoubleClick -string None",
        ))

        let edgeTilingOk = defaults.enableTilingByEdgeDrag == false && defaults.enableTopTilingByEdgeDrag == false
        items.append(PreflightCheck(
            id: "edge-tiling",
            title: "macOS edge tiling",
            detail: edgeTilingOk
                ? "macOS edge tiling is off so screen-edge drags belong to aerofractal."
                : "macOS edge tiling is active and can compete with screen-edge docking.",
            status: edgeTilingOk ? .ok : .actionNeeded,
            fixCommand: "defaults write com.apple.WindowManager EnableTilingByEdgeDrag -bool false && defaults write com.apple.WindowManager EnableTopTilingByEdgeDrag -bool false",
        ))

        let clickDesktopOk = defaults.enableStandardClickToShowDesktop == false
        items.append(PreflightCheck(
            id: "click-desktop",
            title: "Click wallpaper to reveal desktop",
            detail: clickDesktopOk
                ? "Disabled. Double-clicking the Desktop frames it cleanly."
                : "Active. Clicking bare wallpaper can scatter windows before Desktop double-click runs.",
            status: clickDesktopOk ? .ok : .actionNeeded,
            fixCommand: "defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false",
        ))

        let stageManagerOk = defaults.stageManagerEnabled != true
        items.append(PreflightCheck(
            id: "stage-manager",
            title: "Stage Manager",
            detail: stageManagerOk
                ? "Off. aerofractal has sole ownership of window placement."
                : "Stage Manager is enabled and moves windows independently.",
            status: stageManagerOk ? .ok : .actionNeeded,
            fixCommand: "defaults write com.apple.WindowManager GloballyEnabled -bool false",
        ))

        let hotkey61Ok = defaults.symbolicHotkey61Enabled == false
        items.append(PreflightCheck(
            id: "hotkey-61",
            title: "⌃⌥Space input-source shortcut",
            detail: hotkey61Ok
                ? "Free for aerofractal Show Everything (zoom-reset)."
                : "macOS reserves ⌃⌥Space for input source switching (symbolic hotkey 61).",
            status: hotkey61Ok ? .ok : .actionNeeded,
            fixCommand: "defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add 61 '<dict><key>enabled</key><false/></dict>'",
        ))

        return items
    }
}

@MainActor
public func getPreflightWindow(viewModel: TrayMenuModel) -> some Scene {
    SwiftUI.Window("\(aeroSpaceAppName) Setup & Diagnostics", id: preflightWindowId) {
        PreflightDiagnosticsView(viewModel: viewModel)
            .onAppear {
                NSApp.setActivationPolicy(.accessory)
                NSApplication.shared.windows.forEach {
                    if $0.identifier?.rawValue == preflightWindowId {
                        $0.level = .floating
                    }
                }
            }
    }
    .windowResizability(.contentMinSize)
}

private struct PreflightDiagnosticsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case preflight = "Preflight"
        case shortcuts = "Shortcuts"
        var id: String { rawValue }
    }

    @ObservedObject var viewModel: TrayMenuModel
    @State private var tab: Tab = .preflight
    @State private var checks: [PreflightCheck] = []
    @State private var copiedNote: String? = nil
    @State private var copyClearTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(aeroSpaceAppName)
                        .font(.title2.weight(.semibold))
                    Text("v\(aeroSpaceAppVersion) (\(gitShortHash)) · macOS spatial window manager")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("View", selection: $tab) {
                    ForEach(Tab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
            }

            Divider()

            switch tab {
                case .preflight:
                    preflightBody
                case .shortcuts:
                    shortcutsBody
            }
        }
        .padding(18)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 440, idealHeight: 500)
        .onAppear(perform: reloadChecks)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reloadChecks()
        }
    }

    private var preflightBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            let pendingCount = checks.count { $0.status == .actionNeeded }
            HStack {
                Text(pendingCount == 0
                    ? "All macOS permissions and defaults look clean."
                    : "\(pendingCount) \(pendingCount == 1 ? "setting needs" : "settings need") attention for conflict-free docking and shortcuts.")
                    .font(.callout)
                    .foregroundStyle(pendingCount == 0 ? .primary : .secondary)
                Spacer()
                Button("Re-check", action: reloadChecks)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(checks) { item in
                        HStack(alignment: .top, spacing: 10) {
                            statusIcon(for: item.status)
                                .font(.title3)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.headline)
                                Text(item.detail)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            if item.status != .ok, let pane = item.settingsPane {
                                Button("Open Settings") {
                                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            } else if item.status == .actionNeeded, let cmd = item.fixCommand {
                                Button("Copy Fix") { copy(cmd, label: "Copied command for \(item.title)") }
                            }
                        }
                        .padding(10)
                        .background(Color(.controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            HStack(spacing: 10) {
                Button("Copy all defaults commands") {
                    copy(PreflightEvaluator.shellFixSnippet, label: "Copied macOS defaults script")
                }
                Button("Copy nix-darwin snippet") {
                    copy(PreflightEvaluator.nixFixSnippet, label: "Copied nix-darwin snippet")
                }
                if let copiedNote {
                    Text(copiedNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }

    private var shortcutsBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                shortcutRow("⌃⌥Space", "Show Everything (reset camera to root)")
                shortcutRow("⌃⌥↓  /  ⌃⌥↑", "Step camera one level in or out")
                shortcutRow("⌃⌥[  /  ⌃⌥]", "Camera back and forward in history")
                shortcutRow("⌃⌥Return", "Frame focused window (press again to go back)")
                shortcutRow("⌃⌥⇧↓  /  ⌃⌥⇧↑", "Jump camera to next or previous sibling")
                shortcutRow("⌃⌥⇧1–9  /  ⌃⌥1–9", "Save or recall views 1–9 per display")
                shortcutRow("⌃⌥D", "Hide or show the floating Desktop")
                shortcutRow("⌃⌥N", "Open Finder docked beside the focused window")
                Divider()
                shortcutRow("Title-bar drag", "Dock to screen edge (equal shares), window edge (halve), or Desktop middle (float)")
                shortcutRow("Hold 400 ms on centre", "Combine two windows into a tab group")
                shortcutRow("Drag gap seam", "Resize exactly the two adjacent tiles")
                shortcutRow("Double-click title / wallpaper", "Frame that window or the Desktop; again goes back")
                shortcutRow("⌥-pinch / bare pinch", "Continuous camera zoom; release snaps to best-fitting space")
                shortcutRow("⌘⇧-drag (Esc cancels)", "Draw a green framing rectangle over any set of spaces")
                shortcutRow("Green button", "Float a docked window or dock a float (⌥-click for native zoom)")
            }
        }
    }

    private func shortcutRow(_ chord: String, _ desc: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(chord)
                .font(.system(.callout, design: .monospaced).weight(.medium))
                .frame(width: 200, alignment: .leading)
            Text(desc)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 3)
    }

    private func reloadChecks() {
        let screenRecording = CGPreflightScreenCaptureAccess()
        if viewModel.isScreenRecordingGranted != screenRecording {
            viewModel.isScreenRecordingGranted = screenRecording
        }
        checks = PreflightEvaluator.evaluate(
            accessibilityGranted: viewModel.axPermissionStatus == .granted,
            screenRecordingGranted: screenRecording,
            defaults: .live(),
        )
    }

    private func statusIcon(for status: PreflightCheck.Status) -> some View {
        switch status {
            case .ok:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.green)
                    .accessibilityLabel("OK")
            case .optional:
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Color.secondary)
                    .accessibilityLabel("Optional")
            case .actionNeeded:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Color.orange)
                    .accessibilityLabel("Needs attention")
        }
    }

    private func copy(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedNote = label
        copyClearTask?.cancel()
        copyClearTask = Task.startUnstructured { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if copiedNote == label { copiedNote = nil }
        }
    }
}
