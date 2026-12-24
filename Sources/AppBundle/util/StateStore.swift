import Common
import Foundation

/// App state that outlives a run, in one JSON file:
/// `~/Library/Application Support/be.ichim.aerofractal/state.json`. Unit tests get a temporary file
@MainActor
final class StateStore {
    static let shared = StateStore(url: defaultStateStoreUrl())

    struct State: Codable {
        /// Bundle ids whose windows stay out of the layout (`dont-arrange`)
        var dontArrange: Set<String> = []
        /// Keyed by display UUID string
        var arrangements: [String: FrozenWorkspaceArrangement] = [:]
        /// The Screen Recording prompt was shown once; it is never shown again
        var didRequestScreenCapture = false
        /// Per bundle id, the smallest size the app's windows take (`MinSizeCache`)
        var minSizes: [String: CGSize] = [:]
        /// Saved views (`save-view`): display UUID string, then slot "1" to "9"
        var views: [String: [String: SavedView]] = [:]

        init() {}

        /// Each field decodes on its own, so one bad field doesn't wipe the others on the next write
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            dontArrange = (try? container.decodeIfPresent(Set<String>.self, forKey: .dontArrange)) ?? []
            arrangements = (try? container.decodeIfPresent([String: FrozenWorkspaceArrangement].self, forKey: .arrangements)) ?? [:]
            didRequestScreenCapture = (try? container.decodeIfPresent(Bool.self, forKey: .didRequestScreenCapture)) ?? false
            minSizes = (try? container.decodeIfPresent([String: CGSize].self, forKey: .minSizes)) ?? [:]
            views = SavedView.decodeEach(container, forKey: .views)
        }

        /// Sorted, so an unchanged set never rewrites the file differently
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(dontArrange.sorted(), forKey: .dontArrange)
            try container.encode(arrangements, forKey: .arrangements)
            try container.encode(didRequestScreenCapture, forKey: .didRequestScreenCapture)
            try container.encode(minSizes, forKey: .minSizes)
            try container.encode(views, forKey: .views)
        }

        private enum CodingKeys: String, CodingKey {
            case dontArrange, arrangements, didRequestScreenCapture
            case minSizes
            case views
        }
    }

    let url: URL
    private(set) var state = State()
    private(set) var writeCount = 0
    private let minWriteInterval: Duration
    private var isDirty = false
    private var isWriteScheduled = false
    private var lastWrite: ContinuousClock.Instant? = nil

    init(url: URL, minWriteInterval: Duration = .seconds(1)) {
        self.url = url
        self.minWriteInterval = minWriteInterval
        load()
    }

    /// A missing or corrupt file reads as an empty state. Corrupt files are quarantined to `.corrupt` rather than overwritten silently.
    func load() {
        guard let data = try? Data(contentsOf: url) else {
            state = State()
            isDirty = false
            return
        }
        if let decoded = try? JSONDecoder().decode(State.self, from: data) {
            state = decoded
        } else {
            let corruptUrl = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: corruptUrl)
            try? FileManager.default.moveItem(at: url, to: corruptUrl)
            state = State()
        }
        isDirty = false
    }

    /// Mutates the state, then writes it at most once per `minWriteInterval`: changes in between share one write
    func update(_ mutate: (inout State) -> Void) {
        mutate(&state)
        isDirty = true
        if isWriteScheduled { return }
        isWriteScheduled = true
        let delay = lastWrite.map { max(.zero, minWriteInterval - (ContinuousClock.now - $0)) } ?? .zero
        Task.startUnstructured { @MainActor in
            if delay > .zero { try? await Task.sleep(for: delay) }
            self.isWriteScheduled = false
            if self.isDirty { self.flush() }
        }
    }

    /// Writes now, synchronously and atomically: a 0600 temporary file in the 0700 directory, then a rename. Called on quit
    func flush() {
        lastWrite = .now
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        let fileManager = FileManager.default
        let directory = url.deletingLastPathComponent()
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let temp = directory.appending(path: ".\(url.lastPathComponent).\(UUID().uuidString)")
        guard fileManager.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path) // createFile applies the umask
        if unsafe rename(temp.path, url.path) == 0 {
            isDirty = false
            writeCount += 1
        } else {
            try? fileManager.removeItem(at: temp)
        }
    }
}

private func defaultStateStoreUrl() -> URL {
    let directory = isUnitTest
        ? FileManager.default.temporaryDirectory.appending(path: "aerofractal-test-\(ProcessInfo.processInfo.processIdentifier)")
        : URL.applicationSupportDirectory.appending(path: "be.ichim.aerofractal")
    return directory.appending(path: "state.json")
}
