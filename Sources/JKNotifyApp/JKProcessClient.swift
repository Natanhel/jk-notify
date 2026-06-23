import Foundation
#if SPM_MODULE
import JKNotifyCore
#endif

/// Production `JKClient`: shells out to the `jk` CLI with `--json` and decodes the
/// result. All Jenkins access — auth, contexts, queries — lives in `jk`; this app
/// stores no credentials and speaks no Jenkins HTTP itself.
final class JKProcessClient: JKClient, @unchecked Sendable {
    private let executableURL: URL

    /// Resolve the `jk` binary once. Honors an explicit path, then common Homebrew
    /// locations, then `PATH`.
    init(explicitPath: String? = nil) {
        if let explicitPath, FileManager.default.isExecutableFile(atPath: explicitPath) {
            executableURL = URL(fileURLWithPath: explicitPath)
            return
        }
        let candidates = ["/opt/homebrew/bin/jk", "/usr/local/bin/jk", "/usr/bin/jk"]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            executableURL = URL(fileURLWithPath: found)
        } else {
            executableURL = URL(fileURLWithPath: JKProcessClient.resolveFromPATH() ?? "/usr/bin/env")
        }
    }

    private static func resolveFromPATH() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = ["jk"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? nil : path
        } catch {
            return nil
        }
    }

    // MARK: - JKClient

    func contexts() async throws -> [JenkinsContext] {
        // `context ls` is plain text: "  name<TAB>url", active row prefixed with "* ".
        let output = try await runText(["context", "ls"])
        return output.split(separator: "\n").compactMap { line -> JenkinsContext? in
            let isActive = line.hasPrefix("*")
            let trimmed = line.drop(while: { $0 == "*" || $0 == " " })
            let parts = trimmed.split(separator: "\t", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard let name = parts.first, !name.isEmpty else { return nil }
            let url = parts.count > 1 ? parts[1] : ""
            return JenkinsContext(name: name, url: url, isActive: isActive)
        }
    }

    func latestRun(jobPath: String, context: String?) async throws -> Run? {
        // `--select causes` adds fields.causes so we know who triggered the run ("Ran by me").
        let data = try await runJSON(["run", "ls", jobPath, "--limit", "1", "--select", "causes", "--json"], context: context)
        let list = try decode(RunList.self, from: data)
        return list.items.first
    }

    func currentUsername(context: String?) async throws -> String? {
        // `jk auth status` prints a line like "Username: natanhel.p".
        let text = try await runText(["auth", "status"], context: context)
        for line in text.split(separator: "\n") {
            if let range = line.range(of: "Username:") {
                let name = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                return name.isEmpty ? nil : name
            }
        }
        return nil
    }

    func run(jobPath: String, build: Int, context: String?) async throws -> Run {
        let data = try await runJSON(["run", "view", jobPath, String(build), "--json"], context: context)
        return try decode(Run.self, from: data)
    }

    func logTail(jobPath: String, build: Int, lines: Int, context: String?) async throws -> String {
        let text = try await runText(["log", jobPath, String(build), "--plain"], context: context)
        let allLines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return allLines.suffix(lines).joined(separator: "\n")
    }

    func listJobs(folder: String?, context: String?) async throws -> [JobRef] {
        var args = ["job", "ls"]
        if let folder, !folder.isEmpty { args.append(folder) }
        args.append("--json")
        let data = try await runJSON(args, context: context)
        // A controller/folder with no jobs returns the JSON literal `null`; decode as
        // optional so that's an empty list, not a "couldn't read output" error.
        let items = try decode([JobLsItem]?.self, from: data) ?? []
        return items.map { item in
            let path = folder.map { "\($0)/\(item.name)" } ?? item.name
            let color = item.color ?? ""
            // A never-built job and a folder both report empty color; treat empty as a folder
            // hint only loosely — callers can still try to watch either.
            return JobRef(name: item.name, path: path, url: item.url,
                          isFolder: color.isEmpty, colorHint: color)
        }
    }

    // MARK: - Process plumbing

    private struct JobLsItem: Codable { let name: String; let url: String?; let color: String? }

    /// Run `jk` and return raw stdout, throwing a typed `JKError` on non-zero exit.
    private func runJSON(_ args: [String], context: String?) async throws -> Data {
        try await run(arguments: applyContext(args, context: context)).stdout
    }

    private func runText(_ args: [String], context: String? = nil) async throws -> String {
        let result = try await run(arguments: applyContext(args, context: context))
        return String(decoding: result.stdout, as: UTF8.self)
    }

    private func applyContext(_ args: [String], context: String?) -> [String] {
        guard let context, !context.isEmpty else { return args }
        return args + ["-c", context]
    }

    private struct ProcessResult { let stdout: Data; let stderr: Data }

    /// Mutable holder for the two pipe reads; safety is enforced by the dispatch group.
    private final class PipeData: @unchecked Sendable { var out = Data(); var err = Data() }

    private func run(arguments: [String]) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executableURL
            process.arguments = arguments
            let outPipe = Pipe(), errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            // Drain both pipes concurrently so large output (e.g. a console log) can't
            // fill the pipe buffer and deadlock the child before it exits. The dispatch
            // group guarantees both reads finish (happens-before) the notify block.
            let box = PipeData()
            let group = DispatchGroup()
            let readQueue = DispatchQueue(label: "jk.pipe.read", attributes: .concurrent)
            group.enter(); readQueue.async { box.out = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            group.enter(); readQueue.async { box.err = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }

            process.terminationHandler = { proc in
                group.notify(queue: readQueue) {
                    if proc.terminationStatus == 0 {
                        continuation.resume(returning: ProcessResult(stdout: box.out, stderr: box.err))
                    } else {
                        continuation.resume(throwing: JKError(exitCode: proc.terminationStatus))
                    }
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: JKError.launchFailed(error.localizedDescription))
            }
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw JKError.decode(error.localizedDescription)
        }
    }
}
