import AppKit
import UserNotifications
#if SPM_MODULE
import JKNotifyCore
#endif

/// Turns a `FinishedEvent` into the user-facing alert: the "Ting!" (a system sound,
/// distinct for good vs. bad), plus a best-effort Notification Center banner.
///
/// Sound + the floating window are the primary signal (they work unsigned); the
/// banner is a bonus that depends on the bundle being trusted by the system.
/// Available macOS system sounds (names usable with `NSSound(named:)`), read from the
/// system sound folder so the picker reflects what's actually installed.
enum SystemSound {
    static let available: [String] = {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? []
        let parsed = names.filter { $0.hasSuffix(".aiff") }.map { ($0 as NSString).deletingPathExtension }.sorted()
        return parsed.isEmpty ? ["Glass", "Ping", "Funk", "Basso", "Hero", "Submarine", "Tink"] : parsed
    }()
}

@MainActor
final class Notifier {
    var soundEnabled = true
    var successSoundName = "Glass"   // the user-selected "Ting" for a successful finish
    /// Only notify for these results (default: everything). Lets the user mute, e.g., successes.
    var resultsToNotify: Set<BuildResult> = [.success, .failure, .unstable, .aborted, .notBuilt]

    private var lastSoundAt: Date?
    private var didRequestAuthorization = false

    func notify(_ event: FinishedEvent) {
        guard resultsToNotify.contains(event.result) else { return }
        playSound(for: event.result)
        postBanner(for: event)
    }

    private func playSound(for result: BuildResult) {
        guard soundEnabled else { return }
        // Coalesce a burst of completions into a single Ting (design: ≤2s window).
        let now = Date()
        if let last = lastSoundAt, now.timeIntervalSince(last) < 2 { return }
        lastSoundAt = now

        let soundName: NSSound.Name = result.isGood ? NSSound.Name(successSoundName) : "Basso"
        NSSound(named: soundName)?.play()
    }

    private func postBanner(for event: FinishedEvent) {
        let center = UNUserNotificationCenter.current()
        requestAuthorizationIfNeeded(center)

        let content = UNMutableNotificationContent()
        let build = event.buildNumber.map { " #\($0)" } ?? ""
        content.title = "\(event.label)\(build)"
        content.body = bodyText(for: event.result)
        // No sound here — we already played our own Ting.

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.add(request) { _ in /* best effort; ignore failures on unsigned builds */ }
    }

    private func bodyText(for result: BuildResult) -> String {
        switch result {
        case .success: return "Passed ✓"
        case .failure: return "Failed ✗"
        case .unstable: return "Unstable"
        case .aborted: return "Aborted"
        case .notBuilt: return "Not built"
        }
    }

    private func requestAuthorizationIfNeeded(_ center: UNUserNotificationCenter) {
        guard !didRequestAuthorization else { return }
        didRequestAuthorization = true
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
}
