private let stageConfigParserTable: [String: any ParserProtocol<StageConfig>] = [
    "enabled": Parser(\.enabled, parseBool),
    "duration-ms": Parser(\.durationMs, parseInt),
]

func parseStageConfig(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> StageConfig {
    parseTable(rawConfig, StageConfig(), stageConfigParserTable, backtrace, &c)
}
