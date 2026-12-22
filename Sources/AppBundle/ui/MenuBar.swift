import Common
import Foundation
import SwiftUI

@MainActor
public func menuBar(viewModel: TrayMenuModel) -> some Scene { // todo should it be converted to "SwiftUI struct"?
    MenuBarExtra {
        if viewModel.axPermissionStatus == .granted {
            Text("In: \(viewModel.spaceName)")
            CameraMenuItems(viewModel: viewModel)
            LayoutMenuItems()
            Divider()
        }
        PermissionMenuItems(viewModel: viewModel)
        PreflightMenuButton()
        if viewModel.axPermissionStatus == .granted {
            if let token: RunSessionGuard = .isServerEnabled, viewModel.lastReloadConfigContainedWarnings {
                Button {
                    Task.startUnstructured {
                        try await runLightSession(.menuBarButton, token) {
                            let args: ReloadConfigCmdArgs = ReloadConfigCmdArgs(rawArgs: []).copy(\.warningsAsErrors, true)
                            _ = await reloadConfig_nonCancellable(args: args)
                        }
                    }
                } label: {
                    Label("Config contains warnings...", systemImage: "exclamationmark.triangle.fill")
                }
            }
            openConfigButton()
            reloadConfigButton(warningsAsErrors: false)
        }
        Divider()
        Button {
            NSWorkspace.shared.open(guideUrl)
        } label: {
            Text("\(aeroSpaceAppName) Guide")
            Text("v\(aeroSpaceAppVersion) \(gitShortHash)")
        }
        Button("Quit \(aeroSpaceAppName)") {
            Task.startUnstructured {
                terminationHandler?.beforeTermination()
                terminateApp()
            }
        }.keyboardShortcut("Q", modifiers: .command)
    } label: {
        switch (viewModel.axPermissionStatus, viewModel.isEnabled) {
            case (.granted, true):
                if viewModel.trayText.isEmpty {
                    Image(systemName: "rectangle.3.group")
                } else {
                    Text(viewModel.trayText)
                }
            case (.granted, false):
                Image(systemName: "pause.circle.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            case (_, _):
                Image(systemName: "exclamationmark.triangle.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
        }
    }
}

private let guideUrl = URL(string: "https://aerofractal.iglustar.io/guide").orDie()

private struct PreflightMenuButton: View {
    @Environment(\.openWindow) private var openWindow: OpenWindowAction

    var body: some View {
        Button("Setup & Diagnostics…") {
            openWindow(id: preflightWindowId)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

/// What the layout items show, refreshed with the tray text
final class LayoutMenuState: ObservableObject {
    @MainActor static let shared = LayoutMenuState()

    private init() {}

    @Published var focusedAppBundleId: String? = nil
    @Published var focusedAppName: String? = nil
    @Published var isDontArrange: Bool = false
    @Published var isDesktopShown: Bool = true
}

/// The front app, not the focused window's: a don't-arrange app's windows leave the tree and never get focus, and the
/// menu must still untick it
@MainActor func updateLayoutMenu(
    frontApp: (bundleId: String?, name: String?)? = NSWorkspace.shared.frontmostApplication.map { ($0.bundleIdentifier, $0.localizedName) },
) {
    let state = LayoutMenuState.shared
    let bundleId = frontApp?.bundleId
    let name = frontApp?.name ?? bundleId
    let isDontArrange = bundleId.map { StateStore.shared.state.dontArrange.contains($0) } ?? false
    let isDesktopShown = focus.workspace.existingDesktop.map { !$0.isHidden } ?? false
    if state.focusedAppBundleId != bundleId { state.focusedAppBundleId = bundleId }
    if state.focusedAppName != name { state.focusedAppName = name }
    if state.isDontArrange != isDontArrange { state.isDontArrange = isDontArrange }
    if state.isDesktopShown != isDesktopShown { state.isDesktopShown = isDesktopShown }

    let model = TrayMenuModel.shared
    let spaceName = spaceName(of: focus.workspace)
    let savedViews = savedViewSlots(of: focus.workspace, views: StateStore.shared.state.views)
    // Once granted it stays granted for the run, so the TCC check stops at the first yes
    let isScreenRecordingGranted = model.isScreenRecordingGranted || CGPreflightScreenCaptureAccess()
    if model.spaceName != spaceName { model.spaceName = spaceName }
    if model.savedViews != savedViews { model.savedViews = savedViews }
    if model.isScreenRecordingGranted != isScreenRecordingGranted { model.isScreenRecordingGranted = isScreenRecordingGranted }
}

/// The camera strip (spec §Menu): Everything, step out and in, back and forward, the saved views
private struct CameraMenuItems: View {
    @ObservedObject var viewModel: TrayMenuModel

    var body: some View {
        Button("Show Everything") { runFromMenu(ZoomResetCommand(args: ZoomResetCmdArgs(rawArgs: []))) }
            .keyboardShortcut(.space, modifiers: [.control, .option])
        Button("Step Out") { runFromMenu(ZoomOutCommand(args: ZoomOutCmdArgs(rawArgs: []))) }
            .keyboardShortcut(.upArrow, modifiers: [.control, .option])
        Button("Step In Toward Focused Window") { runFromMenu(ZoomInCommand(args: ZoomInCmdArgs(rawArgs: []))) }
            .keyboardShortcut(.downArrow, modifiers: [.control, .option])
        Button("Go Back") { runFromMenu(ZoomBackCommand(args: ZoomBackCmdArgs(rawArgs: []))) }
            .keyboardShortcut("[", modifiers: [.control, .option])
        Button("Go Forward") { runFromMenu(ZoomForwardCommand(args: ZoomForwardCmdArgs(rawArgs: []))) }
            .keyboardShortcut("]", modifiers: [.control, .option])
        Menu("Saved Views") {
            ForEach(viewModel.savedViews, id: \.slot) { view in
                Toggle("View \(view.slot)", isOn: Binding(
                    get: { view.isCurrent },
                    set: { _ in runFromMenu(GotoViewCommand(args: GotoViewCmdArgs(rawArgs: [], slot: view.slot))) },
                ))
                .keyboardShortcut(KeyEquivalent(Character(String(view.slot))), modifiers: [.control, .option])
                .disabled(!view.isSaved)
            }
            Divider()
            Menu("Save This View") {
                ForEach(viewModel.savedViews, id: \.slot) { view in
                    Button("View \(view.slot)") { runFromMenu(SaveViewCommand(args: SaveViewCmdArgs(rawArgs: [], slot: view.slot))) }
                        .keyboardShortcut(KeyEquivalent(Character(String(view.slot))), modifiers: [.control, .option, .shift])
                }
            }
        }
    }
}

/// Show Desktop, Arrange, Float All, Don't Arrange
private struct LayoutMenuItems: View {
    @ObservedObject var state: LayoutMenuState = .shared

    var body: some View {
        Toggle("Show Desktop in This Space", isOn: Binding(
            get: { state.isDesktopShown },
            set: { on in runFromMenu(DesktopCommand(args: DesktopCmdArgs(rawArgs: [], action: on ? .show : .hide))) },
        ))
        .keyboardShortcut("d", modifiers: [.control, .option])
        Button("Arrange Windows") { runFromMenu(ArrangeCommand(args: ArrangeCmdArgs(rawArgs: []))) }
        Button("Float All Windows on Desktop") { runFromMenu(FloatAllCommand(args: FloatAllCmdArgs(rawArgs: []))) }
        if let bundleId = state.focusedAppBundleId {
            Toggle("Don't Arrange \"\(state.focusedAppName ?? bundleId)\"", isOn: Binding(
                get: { state.isDontArrange },
                set: { on in
                    runFromMenu(DontArrangeCommand(args: DontArrangeCmdArgs(rawArgs: []).copy(\.appBundleId, bundleId).copy(\.off, !on)))
                },
            ))
        }
    }
}

/// Accessibility and Screen Recording, each ✓ or ✗. A ✗ opens its System Settings pane
private struct PermissionMenuItems: View {
    @ObservedObject var viewModel: TrayMenuModel

    var body: some View {
        permissionRow("Accessibility", isGranted: viewModel.axPermissionStatus == .granted, pane: "Privacy_Accessibility")
        permissionRow("Screen Recording", isGranted: viewModel.isScreenRecordingGranted, pane: "Privacy_ScreenCapture")
    }

    private func permissionRow(_ name: String, isGranted: Bool, pane: String) -> some View {
        Button("\(name) \(isGranted ? "✓" : "✗")") {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)").orDie())
        }
        .disabled(isGranted)
    }
}

@MainActor
private func runFromMenu(_ command: some Command) {
    Task.startUnstructured {
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        try await runLightSession(.menuBarButton, token) {
            _ = await command.run(.defaultEnv)
        }
    }
}

@MainActor @ViewBuilder
func openConfigButton(showShortcutGroup: Bool = false) -> some View {
    let editor = getTextEditorToOpenConfig()
    let button = Button("Open config in '\(editor.lastPathComponent)'") {
        let fallbackConfig: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: configDotfileName)
        switch findCustomConfigUrl() {
            case .file(let url):
                url.open(with: editor)
            case .noCustomConfigExists:
                _ = try? FileManager.default.copyItem(atPath: defaultConfigUrl.path, toPath: fallbackConfig.path)
                fallbackConfig.open(with: editor)
            case .ambiguousConfigError:
                fallbackConfig.open(with: editor)
        }
    }.keyboardShortcut(",", modifiers: .command)
    switch showShortcutGroup {
        case true: shortcutGroup(label: Text("⌘ ,"), content: button)
        case false: button
    }
}

@MainActor @ViewBuilder
func reloadConfigButton(showShortcutGroup: Bool = false, warningsAsErrors: Bool) -> some View {
    if let token: RunSessionGuard = .isServerEnabled {
        let button = Button("Reload config") {
            Task.startUnstructured {
                try await runLightSession(.menuBarButton, token) {
                    let args: ReloadConfigCmdArgs = ReloadConfigCmdArgs(rawArgs: []).copy(\.warningsAsErrors, warningsAsErrors)
                    _ = await reloadConfig_nonCancellable(args: args)
                }
            }
        }.keyboardShortcut("R", modifiers: .command)
        switch showShortcutGroup {
            case true: shortcutGroup(label: Text("⌘ R"), content: button)
            case false: button
        }
    }
}

func shortcutGroup(label: some View, content: some View) -> some View {
    GroupBox {
        VStack(alignment: .trailing, spacing: 6) {
            label
                .foregroundStyle(Color.secondary)
            content
        }
    }
}

func getTextEditorToOpenConfig() -> URL {
    NSWorkspace.shared.urlForApplication(toOpen: findCustomConfigUrl().urlOrNil ?? defaultConfigUrl)?
        .takeIf { $0.lastPathComponent != "Xcode.app" } // Blacklist Xcode. It is too heavy to open plain text files
        ?? URL(filePath: "/System/Applications/TextEdit.app")
}
