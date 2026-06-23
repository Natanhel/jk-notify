import Foundation

/// Crawls a cluster's whole job tree via `jk job ls` (which only lists one level),
/// producing a FLAT list of watchable leaf jobs with full paths. Folders are recursed,
/// not returned. Bounded (depth / total) and concurrency-capped so it can't hammer the
/// controller or run away. Runs in the background; results are cached + persisted.
public struct JobCrawler {
    let client: JKClient
    public var maxDepth: Int
    public var maxJobs: Int
    public var concurrency: Int

    public init(client: JKClient, maxDepth: Int = 5, maxJobs: Int = 3000, concurrency: Int = 6) {
        self.client = client
        self.maxDepth = maxDepth
        self.maxJobs = maxJobs
        self.concurrency = concurrency
    }

    /// Throws if the ROOT listing fails (auth/connectivity) so the caller can surface it;
    /// nested folder failures are best-effort (partial index rather than total failure).
    public func crawl(context: String?) async throws -> [JobRef] {
        var result: [JobRef] = []
        var seen = Set<String>()
        var frontier: [(ref: JobRef?, path: String?, depth: Int)] = []

        let rootItems = try await client.listJobs(folder: nil, context: context)
        ingest(rootItems, depth: 0, into: &result, frontier: &frontier, seen: &seen)

        while !frontier.isEmpty && result.count < maxJobs {
            let level = frontier
            frontier = []
            for chunk in level.chunked(into: concurrency) {
                if result.count >= maxJobs { break }
                let listed = await withTaskGroup(of: (JobRef?, Int, [JobRef]).self) { group -> [(JobRef?, Int, [JobRef])] in
                    let client = self.client
                    for node in chunk {
                        let ref = node.ref, path = node.path, depth = node.depth
                        group.addTask {
                            (ref, depth, (try? await client.listJobs(folder: path, context: context)) ?? [])
                        }
                    }
                    var acc: [(JobRef?, Int, [JobRef])] = []
                    for await item in group { acc.append(item) }
                    return acc
                }
                for (ref, depth, items) in listed {
                    // An ambiguous color-less node that listed nothing was actually a
                    // never-built leaf job, not a folder.
                    if items.isEmpty, let ref { result.append(ref); continue }
                    ingest(items, depth: depth, into: &result, frontier: &frontier, seen: &seen)
                }
            }
        }
        return result
    }

    private func ingest(_ items: [JobRef], depth: Int,
                        into result: inout [JobRef],
                        frontier: inout [(ref: JobRef?, path: String?, depth: Int)],
                        seen: inout Set<String>) {
        for item in items {
            if !(item.colorHint ?? "").isEmpty {
                result.append(item)   // has a build status -> a runnable leaf job
            } else if depth < maxDepth, seen.insert(item.path).inserted {
                frontier.append((item, item.path, depth + 1))   // folder, or never-built job
            }
        }
    }
}

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
}
