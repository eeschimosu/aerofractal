@testable import AppBundle
import Common
import XCTest

/// Plan v0.4 §2.5: tab groups replace AeroSpace's stacked layout of that name, with no compatibility path
@MainActor
final class AccordionGoneTest: XCTestCase {
    /// Spelled in two halves so this file doesn't match itself
    private let word = "accor" + "dion"

    func testNoReferences() {
        setUpWorkspacesForTests()
        assertNil(LayoutCmdArgs.LayoutDescription(rawValue: word))
        assertNil(LayoutCmdArgs.LayoutDescription(rawValue: "h_" + word))
        assertNotNil(parseCommand("layout \(word)").errorOrNil)
        assertEquals(parseConfig("\(word)-padding = 30").strErrors, ["[ERROR] \(word)-padding: Unknown top-level key"])

        // Sources, the shipped docs and config examples, the grammar. The plans keep their history
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        var hits: [String] = []
        for dir in ["Sources", "docs", "grammar"] {
            guard let files = FileManager.default.enumerator(at: repo.appending(path: dir), includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where ["swift", "adoc", "toml", "txt", "md"].contains(file.pathExtension) {
                if file.path.contains("/docs/plans/") || file.lastPathComponent == "AccordionGoneTest.swift" { continue }
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                if text.lowercased().contains(word) { hits.append(file.lastPathComponent) }
            }
        }
        assertEquals(hits, [])
        assertNil(FileManager.default.enumerator(atPath: repo.appending(path: "docs/assets").path)?.allObjects.first { "\($0)".contains(word) })
    }
}
