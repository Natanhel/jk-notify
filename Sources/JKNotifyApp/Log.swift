import Foundation
import os

/// Logs to a plain text file you can tail:  tail -f ~/Library/Logs/jk-notify.log
/// (also mirrors to os.Logger / Console.app under subsystem "com.jknotify.app").
enum Log {
    static func search(_ message: String) { emit("search", message) }
    static func poll(_ message: String) { emit("poll", message) }
    static func app(_ message: String) { emit("app", message) }

    // MARK: - internals

    private static let osLoggers: [String: Logger] = [
        "search": Logger(subsystem: "com.jknotify.app", category: "search"),
        "poll": Logger(subsystem: "com.jknotify.app", category: "poll"),
        "app": Logger(subsystem: "com.jknotify.app", category: "app"),
    ]

    private static let fileURL: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("jk-notify.log")
    }()

    private static let queue = DispatchQueue(label: "com.jknotify.log")

    private static let timeFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func emit(_ category: String, _ message: String) {
        osLoggers[category]?.log("\(message, privacy: .public)")
        let line = "\(timeFormatter.string(from: Date())) [\(category)] \(message)\n"
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                handle.seekToEndOfFile()
                handle.write(data)
            } else {
                try? data.write(to: fileURL)
            }
        }
    }
}
