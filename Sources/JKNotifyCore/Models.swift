import Foundation

/// A registered Jenkins controller, as reported by `jk context ls`.
public struct JenkinsContext: Codable, Equatable, Identifiable, Sendable {
    public let name: String
    public let url: String
    public var isActive: Bool

    public var id: String { name }

    public init(name: String, url: String, isActive: Bool) {
        self.name = name
        self.url = url
        self.isActive = isActive
    }
}

/// A job discovered via `jk job ls` / `jk search`.
public struct JobRef: Codable, Equatable, Identifiable, Sendable {
    public let name: String
    public let path: String
    public let url: String?
    public let isFolder: Bool
    /// Jenkins "color" of the last build (e.g. "blue", "red", "yellow", "*_anime"),
    /// used to show a last-result indicator in search results. Empty for folders.
    public let colorHint: String?

    public var id: String { path }

    public init(name: String, path: String, url: String?, isFolder: Bool, colorHint: String? = nil) {
        self.name = name
        self.path = path
        self.url = url
        self.isFolder = isFolder
        self.colorHint = colorHint
    }
}

/// Lifecycle of a run, normalized from `jk`'s `status`/`result` fields.
public enum RunStatus: String, Codable, Sendable {
    case queued
    case running
    case finished
    case unknown
}

/// Terminal build result, mirroring Jenkins result strings.
public enum BuildResult: String, Codable, Sendable, Equatable {
    case success = "SUCCESS"
    case failure = "FAILURE"
    case unstable = "UNSTABLE"
    case aborted = "ABORTED"
    case notBuilt = "NOT_BUILT"

    /// Only `success` is "good" — everything else warrants attention.
    public var isGood: Bool { self == .success }
}

/// A single run, decoded from `jk run view` / `jk run ls` JSON.
///
/// Both commands share the same field names; unknown fields are ignored and
/// the fields that differ between the two (e.g. `jobPath`) are optional.
public struct Run: Codable, Equatable, Sendable {
    public let number: Int
    public let rawStatus: String?
    public let rawResult: String?
    public let durationMs: Int?
    public let estimatedDurationMs: Int?
    public let rawStartTime: String?
    public let url: String?
    public let jobPath: String?
    public let causes: [RunCause]?       // `jk run view` shape (lowercase userId)
    public let fields: RunFields?        // `jk run ls --select causes` shape (fields.causes, UserID)

    enum CodingKeys: String, CodingKey {
        case number, url, jobPath, causes, fields
        case rawStatus = "status"
        case rawResult = "result"
        case durationMs, estimatedDurationMs
        case rawStartTime = "startTime"
    }

    public init(number: Int, rawStatus: String?, rawResult: String?, durationMs: Int?,
                estimatedDurationMs: Int?, rawStartTime: String?, url: String?, jobPath: String?,
                causes: [RunCause]? = nil, fields: RunFields? = nil) {
        self.number = number
        self.rawStatus = rawStatus
        self.rawResult = rawResult
        self.durationMs = durationMs
        self.estimatedDurationMs = estimatedDurationMs
        self.rawStartTime = rawStartTime
        self.url = url
        self.jobPath = jobPath
        self.causes = causes
        self.fields = fields
    }

    /// The Jenkins userId that triggered this run, if it was user-triggered. Reads
    /// `run view`'s `causes` first, then `run ls --select causes`'s `fields.causes`.
    public var triggeredByUserId: String? {
        if let id = causes?.compactMap({ $0.userId }).first(where: { !$0.isEmpty }) { return id }
        if let id = fields?.causes?.compactMap({ $0.userID }).first(where: { !$0.isEmpty }) { return id }
        return nil
    }

    /// The terminal result, if the run has one.
    public var result: BuildResult? { rawResult.flatMap { BuildResult(rawValue: $0) } }

    /// Normalized lifecycle status. A populated `result` always means finished.
    public var status: RunStatus {
        if result != nil { return .finished }
        switch rawStatus?.lowercased() {
        case "completed", "finished", "done": return .finished
        case "running", "in_progress", "in progress", "building": return .running
        case "queued", "waiting", "not_started", "pending": return .queued
        default: return .unknown
        }
    }

    public var startTime: Date? {
        rawStartTime.flatMap { Run.isoFormatter.date(from: $0) }
    }

    /// Fractional progress (0...0.99) while running, derived from elapsed vs. estimated
    /// duration. `now` lets callers compute elapsed from `startTime` when `durationMs`
    /// is not reported mid-run. Returns nil when not running or no estimate exists.
    public func progress(now: Date) -> Double? {
        guard status == .running, let estimate = estimatedDurationMs, estimate > 0 else { return nil }
        let elapsedMs: Double
        if let durationMs, durationMs > 0 {
            elapsedMs = Double(durationMs)
        } else if let startTime {
            elapsedMs = max(0, now.timeIntervalSince(startTime) * 1000)
        } else {
            return nil
        }
        return min(elapsedMs / Double(estimate), 0.99)
    }

    /// Elapsed milliseconds: reported duration if present, else now − startTime.
    public func elapsedMs(now: Date) -> Int? {
        if let durationMs, durationMs > 0 { return durationMs }
        if let startTime { return max(0, Int(now.timeIntervalSince(startTime) * 1000)) }
        return nil
    }

    static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}

/// A build cause as reported by `jk run view` (lowercase keys).
public struct RunCause: Codable, Equatable, Sendable {
    public let type: String?
    public let userId: String?
    public let userName: String?
}

/// The `fields` object returned by `jk run ls --select causes`.
public struct RunFields: Codable, Equatable, Sendable {
    public let causes: [RunLsCause]?
}

/// A build cause inside `fields.causes` from `jk run ls --select causes` (capitalized keys).
public struct RunLsCause: Codable, Equatable, Sendable {
    public let type: String?
    public let userID: String?
    public let userName: String?

    enum CodingKeys: String, CodingKey {
        case type = "Type"
        case userID = "UserID"
        case userName = "UserName"
    }
}

/// Wrapper for `jk run ls --json`, which nests runs under `items`. A controller with
/// no matching runs may omit `items` entirely (e.g. `{"schemaVersion":"1.0"}`), so
/// decode it defensively to an empty list rather than failing.
public struct RunList: Codable, Sendable {
    public let items: [Run]

    public init(items: [Run]) { self.items = items }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([Run].self, forKey: .items) ?? []
    }

    enum CodingKeys: String, CodingKey { case items }
}
