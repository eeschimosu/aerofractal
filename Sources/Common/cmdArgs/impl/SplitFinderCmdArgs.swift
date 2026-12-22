public struct SplitFinderCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .splitFinder,
        help: split_finder_help_generated,
        flags: [:],
        posArgs: [],
    )
}
