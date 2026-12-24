private let stageConfigParserTable: [String: any ParserProtocol<StageConfig>] = [
    "enabled": Parser(\.enabled, parseBool),
    "duration-ms": Parser(\.durationMs, parseStageDurationMs),
]

private func parseStageDurationMs(_ raw: OrderedJson, _ backtrace: ConfigBacktrace) -> ResOrConfigParseDiagnostic<Int> {
    parseInt(raw, backtrace).flatMap { value in
        guard (1 ... 5000).contains(value) else {
            return .failure(.init(backtrace, "Expected stage.duration-ms between 1 and 5000, got \(value)"))
        }
        return .success(value)
    }
}

func parseStageConfig(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> StageConfig {
    parseTable(rawConfig, StageConfig(), stageConfigParserTable, backtrace, &c)
}
