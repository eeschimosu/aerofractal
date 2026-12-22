public struct DesktopCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .desktop,
        help: desktop_help_generated,
        flags: [:],
        posArgs: [newMandatoryPosArgParser(\.action, parseDesktopAction, placeholder: DesktopCmdArgs.Action.unionLiteral)],
    )
    public var action: Lateinit<Action> = .uninitialized

    public init(rawArgs: [String], action: Action) {
        self.commonState = .init(rawArgs.slice)
        self.action = .initialized(action)
    }

    public enum Action: String, CaseIterable, Sendable {
        case hide, show, toggle
    }
}

private func parseDesktopAction(i: PosArgParserInput) -> ParsedCliArgs<DesktopCmdArgs.Action> {
    .init(parseEnum(i.arg, DesktopCmdArgs.Action.self), advanceBy: 1)
}
