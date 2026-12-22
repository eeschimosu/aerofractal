public struct ZoomInCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .zoomIn,
        help: zoom_in_help_generated,
        flags: [
            "--window-id": windowIdSubArgParser(),
            "--window": trueBoolFlag(\.window),
            "--desktop": trueBoolFlag(\.desktop),
        ],
        posArgs: [],
        conflictingOptions: [
            ["--window", "--desktop"],
        ],
    )

    /// Camera to the window; again: back
    public var window: Bool = false
    /// Camera to the Desktop; again: back
    public var desktop: Bool = false
}
