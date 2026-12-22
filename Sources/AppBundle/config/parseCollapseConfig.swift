import AppKit

private let collapseConfigParserTable: [String: any ParserProtocol<CollapseConfig>] = [
    "below": Parser(\.below, parseSize),
]

func parseCollapseConfig(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> CollapseConfig {
    parseTable(rawConfig, CollapseConfig(), collapseConfigParserTable, backtrace, &c)
}

/// `[width, height]` in points
private func parseSize(_ raw: OrderedJson, _ backtrace: ConfigBacktrace) -> ResOrConfigParseDiagnostic<CGSize> {
    guard let array = raw.asArrayOrNil, array.count == 2,
          let width = array[0].asIntOrNil, let height = array[1].asIntOrNil, width >= 0, height >= 0
    else {
        return .failure(.init(backtrace, "Expected [width, height]: two non-negative integers"))
    }
    return .success(CGSize(width: width, height: height))
}
