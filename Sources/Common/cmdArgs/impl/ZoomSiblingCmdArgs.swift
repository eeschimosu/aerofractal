public struct ZoomSiblingCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .zoomSibling,
        help: zoom_sibling_help_generated,
        flags: [
            "--next": trueBoolFlag(\.next),
            "--prev": trueBoolFlag(\.prev),
        ],
        posArgs: [],
        conflictingOptions: [
            ["--next", "--prev"],
        ],
    )

    public var next: Bool = false
    public var prev: Bool = false
}

func parseZoomSiblingCmdArgs(_ args: StrArrSlice) -> ParsedCmd<ZoomSiblingCmdArgs> {
    parseSpecificCmdArgs(ZoomSiblingCmdArgs(rawArgs: args), args)
        .filter("Either --next or --prev must be specified") { $0.next || $0.prev }
}
