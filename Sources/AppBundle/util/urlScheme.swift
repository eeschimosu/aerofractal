import AppKit
import Common
import os

let urlSchemeLog = Logger(subsystem: aeroSpaceAppId, category: "url")

/// `aerofractal://` URLs. An allowlist: each URL maps to one fixed command or to nothing, never to a command line
enum UrlSchemeAction: Equatable {
    case arrange, floatAll, back, forward, zoomOut, zoomIn, everything, desktop
    case view(Int)

    /// `aerofractal://<action>` or `aerofractal://view/<1-9>`. Anything else is nil, including extra path parts, a
    /// query, a fragment, a user or a port
    static func parse(_ string: String) -> UrlSchemeAction? {
        guard let components = URLComponents(string: string), components.scheme?.lowercased() == "aerofractal",
              components.query == nil, components.fragment == nil, components.user == nil, components.port == nil,
              let host = components.host?.lowercased()
        else { return nil }
        let path = components.path.split(separator: "/").map(String.init)
        switch (host, path.count) {
            case ("arrange", 0): return .arrange
            case ("float-all", 0): return .floatAll
            case ("back", 0): return .back
            case ("forward", 0): return .forward
            case ("zoom-out", 0): return .zoomOut
            case ("zoom-in", 0): return .zoomIn
            case ("everything", 0): return .everything
            case ("desktop", 0): return .desktop
            case ("view", 1): return parseViewSlot(path[0]).getIgnoringErrorsOrNil().map { .view($0) }
            default: return nil
        }
    }

    var command: any Command {
        switch self {
            case .arrange: ArrangeCommand(args: ArrangeCmdArgs(rawArgs: []))
            case .floatAll: FloatAllCommand(args: FloatAllCmdArgs(rawArgs: []))
            case .back: ZoomBackCommand(args: ZoomBackCmdArgs(rawArgs: []))
            case .forward: ZoomForwardCommand(args: ZoomForwardCmdArgs(rawArgs: []))
            case .zoomOut: ZoomOutCommand(args: ZoomOutCmdArgs(rawArgs: []))
            case .zoomIn: ZoomInCommand(args: ZoomInCmdArgs(rawArgs: []))
            case .everything: ZoomResetCommand(args: ZoomResetCmdArgs(rawArgs: []))
            case .desktop: DesktopCommand(args: DesktopCmdArgs(rawArgs: [], action: .toggle))
            case .view(let slot): GotoViewCommand(args: GotoViewCmdArgs(rawArgs: [], slot: slot))
        }
    }
}

/// The `kAEGetURL` Apple Event handler. Registered once the server runs, so a URL that launches the app is dropped
@MainActor
final class UrlSchemeHandler: NSObject {
    static let shared = UrlSchemeHandler()

    func register() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handle(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL),
        )
    }

    @objc private func handle(_ event: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else { return }
        guard let action = UrlSchemeAction.parse(string) else {
            urlSchemeLog.notice("Ignored URL \(string, privacy: .private): not on the allowlist")
            return
        }
        let command = action.command
        Task.startUnstructured {
            guard let token: RunSessionGuard = .isServerEnabled else { return }
            try await runLightSession(.socketServer(command.args), token) {
                _ = await command.run(.defaultEnv)
            }
        }
    }
}
