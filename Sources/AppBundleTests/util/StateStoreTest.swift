@testable import AppBundle
import Common
import XCTest

@MainActor
final class StateStoreTest: XCTestCase {
    private var url: URL!

    override func setUp() async throws {
        setUpWorkspacesForTests()
        url = FileManager.default.temporaryDirectory.appending(path: "aerofractal-state-\(UUID().uuidString)/state.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testRoundTrip() {
        let store = StateStore(url: url)
        store.update { $0.dontArrange = ["com.apple.Notes", "com.spotify.client"] }
        store.update { $0.arrangements["display-uuid"] = FrozenWorkspaceArrangement(focus.workspace, titleHashes: [:]) }
        store.update { $0.didRequestScreenCapture = true }
        store.flush()
        let reloaded = StateStore(url: url)
        assertTrue(reloaded.state.didRequestScreenCapture)
        assertEquals(reloaded.state.dontArrange, ["com.apple.Notes", "com.spotify.client"])
        assertEquals(reloaded.state.arrangements.keys.sorted(), ["display-uuid"])
    }

    func testCorruptFileIgnored() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: url)
        let store = StateStore(url: url)
        assertEquals(store.state.dontArrange, [])
        assertTrue(store.state.arrangements.isEmpty)
        store.update { $0.dontArrange = ["a"] }
        store.flush()
        assertEquals(StateStore(url: url).state.dontArrange, ["a"])
    }

    func testFieldsDecodeIndependently() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"dontArrange": ["com.apple.Notes"], "arrangements": ["not", "a", "dictionary"]}"#.utf8).write(to: url)
        let store = StateStore(url: url)
        assertEquals(store.state.dontArrange, ["com.apple.Notes"])
        assertTrue(store.state.arrangements.isEmpty)
        assertFalse(store.state.didRequestScreenCapture)
        try Data(#"{"arrangements": {}}"#.utf8).write(to: url) // a missing key
        store.load()
        assertEquals(store.state.dontArrange, [])
    }

    func testWritesSortedPrivateFile() throws {
        let store = StateStore(url: url)
        store.update { $0.dontArrange = ["c", "a", "b"] }
        store.flush()
        let json = try String(contentsOf: url, encoding: .utf8)
        assertTrue(json.contains(#"["#) && json.range(of: #""a""#)!.lowerBound < json.range(of: #""b""#)!.lowerBound)
        assertTrue(json.range(of: #""b""#)!.lowerBound < json.range(of: #""c""#)!.lowerBound)
        let fileMode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        let dirMode = try FileManager.default.attributesOfItem(atPath: url.deletingLastPathComponent().path)[.posixPermissions] as? Int
        assertEquals(fileMode, 0o600)
        assertEquals(dirMode, 0o700)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        assertEquals(leftovers, ["state.json"])
    }

    func testCoalescedWrites() async throws {
        let store = StateStore(url: url, minWriteInterval: .milliseconds(200))
        store.update { $0.dontArrange.insert("a") }
        store.update { $0.dontArrange.insert("b") }
        store.update { $0.dontArrange.insert("c") }
        assertEquals(store.writeCount, 0) // scheduled, not written yet
        try await waitUntil { store.writeCount >= 1 }
        try await Task.sleep(for: .milliseconds(50))
        assertEquals(store.writeCount, 1) // three updates, one write
        assertEquals(StateStore(url: url).state.dontArrange, ["a", "b", "c"])

        // Within the interval after that write, further updates share one later write
        store.update { $0.dontArrange.insert("d") }
        store.update { $0.dontArrange.insert("e") }
        assertEquals(store.writeCount, 1)
        try await waitUntil { store.writeCount >= 2 }
        assertEquals(store.writeCount, 2)
        assertEquals(StateStore(url: url).state.dontArrange, ["a", "b", "c", "d", "e"])
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        assertTrue(condition())
    }
}
