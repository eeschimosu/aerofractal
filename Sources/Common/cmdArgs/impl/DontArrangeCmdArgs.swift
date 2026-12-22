public struct DontArrangeCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .dontArrange,
        help: dont_arrange_help_generated,
        flags: [
            "--app": singleValueSubArgParser(\.appBundleId, "<bundle-id>", Result.success),
            "--off": trueBoolFlag(\.off),
        ],
        posArgs: [],
    )

    public var appBundleId: String? = nil
    public var off: Bool = false
}
