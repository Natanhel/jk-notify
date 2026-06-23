import Foundation

/// Typed errors mapped from `jk`'s documented exit codes.
public enum JKError: Error, Equatable, Sendable {
    case general
    case validation
    case notFound
    case auth
    case permission
    case connectivity
    case timeout
    case unsupported
    case other(Int)
    case launchFailed(String)
    case decode(String)

    /// Map a process exit code to a typed error. Exit code 0 is success and must
    /// not be passed here.
    public init(exitCode: Int32) {
        switch exitCode {
        case 1: self = .general
        case 2: self = .validation
        case 3: self = .notFound
        case 4: self = .auth
        case 5: self = .permission
        case 6: self = .connectivity
        case 7: self = .timeout
        case 8: self = .unsupported
        default: self = .other(Int(exitCode))
        }
    }

    /// A short, end-user-facing message — written to explain and, where possible, direct.
    public var userMessage: String {
        switch self {
        case .general: return "jk reported an error"
        case .validation: return "Invalid request to jk"
        case .notFound: return "Job or run not found"
        case .auth: return "Not signed in — run jk auth login"
        case .permission: return "Permission denied on this Jenkins"
        case .connectivity: return "Can't reach Jenkins"
        case .timeout: return "Jenkins timed out"
        case .unsupported: return "Unsupported by this Jenkins"
        case .other(let code): return "jk exited with code \(code)"
        case .launchFailed(let why): return "Couldn't launch jk: \(why)"
        case .decode(let why): return "Couldn't read jk output: \(why)"
        }
    }
}

/// The seam between the watch engine and the `jk` CLI. Production code shells out
/// (`JKProcessClient`); tests inject a fake that returns fixtures.
public protocol JKClient: Sendable {
    /// Registered controllers (`jk context ls`).
    func contexts() async throws -> [JenkinsContext]
    /// Most recent run of a job (`jk run ls <job> --limit 1 --json`), or nil if it has none.
    func latestRun(jobPath: String, context: String?) async throws -> Run?
    /// A specific run (`jk run view <job> <build> --json`).
    func run(jobPath: String, build: Int, context: String?) async throws -> Run
    /// Last `lines` of console output (`jk log <job> <build>`), best-effort.
    func logTail(jobPath: String, build: Int, lines: Int, context: String?) async throws -> String
    /// Jobs in a folder (`jk job ls [folder] --json`); root when folder is nil.
    func listJobs(folder: String?, context: String?) async throws -> [JobRef]
    /// The authenticated username for a context (`jk auth status`), used for "Ran by me".
    func currentUsername(context: String?) async throws -> String?
}
