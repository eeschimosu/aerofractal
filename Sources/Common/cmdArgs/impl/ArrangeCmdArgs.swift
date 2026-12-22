public struct ArrangeCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .arrange,
        help: arrange_help_generated,
        flags: [:],
        posArgs: [],
    )
}
