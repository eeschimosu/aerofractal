public struct SaveViewCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .saveView,
        help: save_view_help_generated,
        flags: [:],
        posArgs: [newMandatoryPosArgParser(\.slot, parseViewSlot, placeholder: "<slot>")],
    )
    public var slot: Lateinit<Int> = .uninitialized

    public init(rawArgs: [String], slot: Int) {
        self.commonState = .init(rawArgs.slice)
        self.slot = .initialized(slot)
    }
}

/// Saved views 1 to 9 per display
public let viewSlots = 1 ... 9

public func parseViewSlot(_ raw: String) -> ResOrStr<Int> {
    Int(raw).flatMap { viewSlots.contains($0) ? $0 : nil }.toResult("Can't parse '\(raw)'. Expected a view slot from 1 to 9")
}

func parseViewSlot(i: PosArgParserInput) -> ParsedCliArgs<Int> {
    .init(parseViewSlot(i.arg), advanceBy: 1)
}
