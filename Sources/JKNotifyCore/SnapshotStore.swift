import Foundation

/// Persists the last-known watch snapshots (keyed by watch id) so the panel shows job
/// state instantly on launch instead of "Loading…", then refreshes in the background.
public struct SnapshotStore {
    private let fileURL: URL

    public init(directory: URL? = nil) {
        let dir = directory ?? WatchStore.defaultDirectory()
        self.fileURL = dir.appendingPathComponent("snapshots.json")
    }

    public func load() -> [String: WatchSnapshot] {
        guard let data = try? Data(contentsOf: fileURL) else { return [:] }
        return (try? JSONDecoder().decode([String: WatchSnapshot].self, from: data)) ?? [:]
    }

    public func save(_ snapshots: [String: WatchSnapshot]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(snapshots)
        try data.write(to: fileURL, options: .atomic)
    }
}
