private let gesturesConfigParserTable: [String: any ParserProtocol<GesturesConfig>] = [
    "enabled": Parser(\.enabled, parseBool),
]

func parseGesturesConfig(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> GesturesConfig {
    parseTable(rawConfig, GesturesConfig(), gesturesConfigParserTable, backtrace, &c)
}
