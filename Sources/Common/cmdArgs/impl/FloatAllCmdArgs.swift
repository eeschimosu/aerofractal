public struct FloatAllCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .floatAll,
        help: float_all_help_generated,
        flags: [:],
        posArgs: [],
    )
}
