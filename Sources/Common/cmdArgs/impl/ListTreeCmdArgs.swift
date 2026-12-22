public struct ListTreeCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .listTree,
        help: list_tree_help_generated,
        flags: [
            "--workspace": workspaceSubArgParser(),
            "--all": trueBoolFlag(\.all),
        ],
        posArgs: [],
        conflictingOptions: [
            ["--all", "--workspace"],
        ],
    )

    public var all: Bool = false
}
