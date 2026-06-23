import Foundation

/// A flat, persisted index of all jobs per cluster, so search is instant on startup
/// (load from disk) and we only re-crawl when the index is missing or stale.
public struct JobIndex: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public var jobs: [JobRef]
        public var updatedAt: Date
        public init(jobs: [JobRef], updatedAt: Date) {
            self.jobs = jobs
            self.updatedAt = updatedAt
        }
    }

    public var clusters: [String: Entry]

    public init(clusters: [String: Entry] = [:]) { self.clusters = clusters }

    public func jobs(for cluster: String) -> [JobRef] { clusters[cluster]?.jobs ?? [] }

    /// Whether a cluster's index is missing or older than `maxAge`.
    public func isStale(_ cluster: String, maxAge: TimeInterval, now: Date) -> Bool {
        guard let entry = clusters[cluster] else { return true }
        return now.timeIntervalSince(entry.updatedAt) > maxAge
    }

    public mutating func set(_ jobs: [JobRef], for cluster: String, at date: Date) {
        clusters[cluster] = Entry(jobs: jobs, updatedAt: date)
    }
}

/// Persists the `JobIndex` to `~/Library/Application Support/jk-notify/job-index.json`.
public struct JobIndexStore {
    private let fileURL: URL

    public init(directory: URL? = nil) {
        let dir = directory ?? WatchStore.defaultDirectory()
        self.fileURL = dir.appendingPathComponent("job-index.json")
    }

    /// Returns an empty index if the file is missing or corrupt (never crashes startup).
    public func load() -> JobIndex {
        guard let data = try? Data(contentsOf: fileURL) else { return JobIndex() }
        return (try? JSONDecoder().decode(JobIndex.self, from: data)) ?? JobIndex()
    }

    public func save(_ index: JobIndex) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(index)
        try data.write(to: fileURL, options: .atomic)
    }
}
