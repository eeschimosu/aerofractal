private let dockConfigParserTable: [String: any ParserProtocol<DockConfig>] = [
    "enabled": Parser(\.enabled, parseBool),
]

func parseDockConfig(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> DockConfig {
    parseTable(rawConfig, DockConfig(), dockConfigParserTable, backtrace, &c)
}
