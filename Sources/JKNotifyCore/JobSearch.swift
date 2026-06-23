import Foundation

/// Pure job-search filtering, kept in the core so it can be unit-tested.
public enum JobSearch {
    /// Filter jobs by a case-insensitive substring of the name. Prefix matches rank
    /// first, then alphabetical; capped at `limit`.
    ///
    /// An empty query returns all jobs — used when drilling into a folder to list its
    /// children. This case is explicit because Swift's `String.contains("")` is `false`,
    /// which would otherwise drop every result.
    public static func filter(_ jobs: [JobRef], query: String, limit: Int) -> [JobRef] {
        // Split the query into tokens (on whitespace or "/") and require every token to
        // appear somewhere in the job's full path — so "datahub prod" and "datahub/prod"
        // both find "Datahub/Datahub.Production.Build". Empty query returns everything.
        let tokens = query.lowercased().split(whereSeparator: { $0 == " " || $0 == "/" }).map(String.init)
        let matched: [JobRef]
        if tokens.isEmpty {
            matched = jobs
        } else {
            matched = jobs.filter { job in
                let haystack = job.path.lowercased()
                return tokens.allSatisfy { haystack.contains($0) }
            }
        }
        let firstToken = tokens.first ?? ""
        let sorted = matched.sorted { a, b in
            // Jobs whose leaf name starts with the query rank first, then shortest path, then alpha.
            let aPrefix = a.name.lowercased().hasPrefix(firstToken)
            let bPrefix = b.name.lowercased().hasPrefix(firstToken)
            if aPrefix != bPrefix { return aPrefix }
            if a.path.count != b.path.count { return a.path.count < b.path.count }
            return a.path.lowercased() < b.path.lowercased()
        }
        return Array(sorted.prefix(limit))
    }
}
