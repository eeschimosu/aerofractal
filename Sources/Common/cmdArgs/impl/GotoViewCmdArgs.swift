public struct GotoViewCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .gotoView,
        help: goto_view_help_generated,
        flags: [:],
        posArgs: [newMandatoryPosArgParser(\.slot, parseViewSlot, placeholder: "<slot>")],
    )
    public var slot: Lateinit<Int> = .uninitialized

    public init(rawArgs: [String], slot: Int) {
        self.commonState = .init(rawArgs.slice)
        self.slot = .initialized(slot)
    }
}
