import Foundation

/// Persists the watch list as JSON. Clusters are NOT stored here — they are read
/// live from `jk context ls`; only the user's chosen watches live on disk.
public struct WatchStore {
    private let fileURL: URL

    /// Defaults to `~/Library/Application Support/jk-notify/watches.json`.
    /// Tests inject a temp directory.
    public init(directory: URL? = nil) {
        let dir = directory ?? WatchStore.defaultDirectory()
        self.fileURL = dir.appendingPathComponent("watches.json")
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("jk-notify", isDirectory: true)
    }

    /// Load watches; returns an empty array if the file is missing or corrupt
    /// (a damaged file must never crash or block startup).
    public func load() -> [Watch] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([Watch].self, from: data)) ?? []
    }

    public func save(_ watches: [Watch]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(watches)
        try data.write(to: fileURL, options: .atomic)
    }
}
