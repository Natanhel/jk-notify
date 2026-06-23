import Foundation

/// A job the user has chosen to watch.
public struct Watch: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var jobPath: String
    public var context: String?     // nil = active context
    public var label: String
    public var pinnedBuild: Int?    // nil = always track the latest build

    public init(id: String = UUID().uuidString, jobPath: String, context: String? = nil,
                label: String? = nil, pinnedBuild: Int? = nil) {
        self.id = id
        self.jobPath = jobPath
        self.context = context
        self.label = label ?? Watch.deriveLabel(from: jobPath)
        self.pinnedBuild = pinnedBuild
    }

    /// Last path segment makes a friendly default label (e.g. "team/app/deploy" -> "deploy").
    public static func deriveLabel(from jobPath: String) -> String {
        jobPath.split(separator: "/").last.map(String.init) ?? jobPath
    }
}

/// The current, display-ready state of a watch — what the UI renders.
public struct WatchSnapshot: Equatable, Sendable, Codable {
    public var status: RunStatus
    public var result: BuildResult?
    public var buildNumber: Int?
    public var progress: Double?
    public var url: String?
    public var detail: String
    public var lastUpdated: Date
    public var errorMessage: String?
    public var triggeredByUserId: String?
    public var timing: String?

    public init(status: RunStatus, result: BuildResult? = nil, buildNumber: Int? = nil,
                progress: Double? = nil, url: String? = nil, detail: String = "",
                lastUpdated: Date, errorMessage: String? = nil, triggeredByUserId: String? = nil,
                timing: String? = nil) {
        self.status = status
        self.result = result
        self.buildNumber = buildNumber
        self.progress = progress
        self.url = url
        self.detail = detail
        self.lastUpdated = lastUpdated
        self.errorMessage = errorMessage
        self.triggeredByUserId = triggeredByUserId
        self.timing = timing
    }
}

/// Emitted exactly once when a watched run transitions into a finished state.
public struct FinishedEvent: Equatable, Sendable {
    public let watchID: String
    public let jobPath: String
    public let label: String
    public let buildNumber: Int?
    public let result: BuildResult
}

/// Tracks a set of watches, polls each through a `JKClient`, and detects the
/// running -> finished edge so completions fire a `FinishedEvent` exactly once.
///
/// The state-machine logic lives in `ingest`, which is pure and synchronous so it
/// can be tested without timers or async. `pollAll` is the thin async layer that
/// fetches from the client and feeds `ingest`.
public final class WatchEngine {
    public private(set) var watches: [Watch] = []
    public private(set) var snapshots: [String: WatchSnapshot] = [:]

    /// Called for each detected completion. Set by the app to drive the notifier.
    public var onFinished: ((FinishedEvent) -> Void)?
    /// Called after any snapshot changes, so the UI can refresh.
    public var onChange: (() -> Void)?

    private let client: JKClient
    private var lastStatus: [String: RunStatus] = [:]
    private var lastBuild: [String: Int] = [:]

    public init(client: JKClient) { self.client = client }

    // MARK: - Watch list management

    /// Seed last-known snapshots (from disk) so rows show instantly on launch instead of
    /// "Loading…". Also seeds the edge-detection state so the first poll doesn't re-fire
    /// notifications for completions that already happened before launch.
    public func seed(_ snapshots: [String: WatchSnapshot]) {
        let liveIDs = Set(watches.map(\.id))
        let filtered = snapshots.filter { liveIDs.contains($0.key) }
        self.snapshots = filtered
        for (id, snapshot) in filtered {
            lastStatus[id] = snapshot.status
            if let number = snapshot.buildNumber { lastBuild[id] = number }
        }
        onChange?()
    }

    public func setWatches(_ newWatches: [Watch]) {
        watches = newWatches
        // Drop bookkeeping for removed watches.
        let liveIDs = Set(newWatches.map(\.id))
        snapshots = snapshots.filter { liveIDs.contains($0.key) }
        lastStatus = lastStatus.filter { liveIDs.contains($0.key) }
        lastBuild = lastBuild.filter { liveIDs.contains($0.key) }
        onChange?()
    }

    public func add(_ watch: Watch) {
        guard !watches.contains(where: { $0.id == watch.id }) else { return }
        watches.append(watch)
        onChange?()
    }

    public func remove(id: String) {
        watches.removeAll { $0.id == id }
        snapshots[id] = nil
        lastStatus[id] = nil
        lastBuild[id] = nil
        onChange?()
    }

    // MARK: - Pure state machine (the TDD surface)

    /// Apply a single poll result for one watch. Returns a `FinishedEvent` iff this
    /// result represents a *transition* into a finished state that the user should
    /// hear about. Pure and synchronous — drives all the engine's behavior.
    @discardableResult
    public func ingest(_ run: Run?, error: JKError?, for watch: Watch, now: Date) -> FinishedEvent? {
        let key = watch.id

        if let error {
            // Preserve last-known build/status so a transient error doesn't lose the
            // completion edge; just surface the error and mark the row stale.
            var snapshot = snapshots[key] ?? WatchSnapshot(status: .unknown, lastUpdated: now)
            snapshot.errorMessage = error.userMessage
            snapshot.lastUpdated = now
            snapshots[key] = snapshot
            onChange?()
            return nil
        }

        guard let run else {
            // Job exists but has no builds yet.
            snapshots[key] = WatchSnapshot(status: .queued, detail: "No builds yet", lastUpdated: now)
            onChange?()
            return nil
        }

        let newStatus = run.status
        let previousStatus = lastStatus[key]
        let previousBuild = lastBuild[key]

        var event: FinishedEvent? = nil
        if newStatus == .finished, let result = run.result {
            if previousBuild == nil {
                // First time we ever see this watch and it's already done -> historical, stay quiet.
            } else if run.number > previousBuild! {
                // A newer build finished since we started watching -> notify.
                event = makeEvent(watch: watch, run: run, result: result)
            } else if run.number == previousBuild!
                        && (previousStatus == .running || previousStatus == .queued || previousStatus == .unknown) {
                // The very build we were tracking just crossed the finish line -> notify.
                event = makeEvent(watch: watch, run: run, result: result)
            }
        }

        lastStatus[key] = newStatus
        lastBuild[key] = run.number
        snapshots[key] = makeSnapshot(run, now: now)
        onChange?()
        if let event { onFinished?(event) }
        return event
    }

    // MARK: - Async polling

    /// Poll every watch once. Errors are folded into snapshots, never thrown.
    public func pollAll(now: Date = Date()) async {
        for watch in watches {
            await poll(watch, now: now)
        }
    }

    private func poll(_ watch: Watch, now: Date) async {
        do {
            let run: Run?
            if let pinned = watch.pinnedBuild {
                run = try await client.run(jobPath: watch.jobPath, build: pinned, context: watch.context)
            } else {
                run = try await client.latestRun(jobPath: watch.jobPath, context: watch.context)
            }
            ingest(run, error: nil, for: watch, now: now)
        } catch let error as JKError {
            ingest(nil, error: error, for: watch, now: now)
        } catch {
            ingest(nil, error: .launchFailed(error.localizedDescription), for: watch, now: now)
        }
    }

    // MARK: - Helpers

    private func makeEvent(watch: Watch, run: Run, result: BuildResult) -> FinishedEvent {
        FinishedEvent(watchID: watch.id, jobPath: watch.jobPath, label: watch.label,
                      buildNumber: run.number, result: result)
    }

    private func makeSnapshot(_ run: Run, now: Date) -> WatchSnapshot {
        WatchSnapshot(
            status: run.status,
            result: run.result,
            buildNumber: run.number,
            progress: run.progress(now: now),
            url: run.url,
            detail: WatchEngine.detailText(for: run, now: now),
            lastUpdated: now,
            errorMessage: nil,
            triggeredByUserId: run.triggeredByUserId,
            timing: WatchEngine.runningTiming(for: run, now: now)
        )
    }

    /// Human-readable line for a row: result + duration when finished, progress when running.
    public static func detailText(for run: Run, now: Date) -> String {
        switch run.status {
        case .finished:
            let duration = run.durationMs.map { " · " + formatDuration(ms: $0) } ?? ""
            switch run.result {
            case .success: return "Passed" + duration
            case .failure: return "Failed" + duration
            case .unstable: return "Unstable" + duration
            case .aborted: return "Aborted" + duration
            case .notBuilt: return "Not built"
            case nil: return "Finished" + duration
            }
        case .running:
            if let estimate = run.estimatedDurationMs, estimate > 0, let elapsed = run.elapsedMs(now: now) {
                let remaining = estimate - elapsed
                return remaining > 0 ? "~\(coarseDuration(ms: remaining)) left" : "running longer than usual"
            }
            return "Running…"
        case .queued:
            return "Queued"
        case .unknown:
            return "—"
        }
    }

    /// Milliseconds -> "2m04s" / "45s".
    public static func formatDuration(ms: Int) -> String {
        let totalSeconds = ms / 1000
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if minutes == 0 { return "\(seconds)s" }
        return String(format: "%dm%02ds", minutes, seconds)
    }

    /// Coarse duration for an estimate: "4m" / "45s" (rounded).
    public static func coarseDuration(ms: Int) -> String {
        if ms >= 60_000 { return "\(Int((Double(ms) / 60_000).rounded()))m" }
        return "\(Int((Double(ms) / 1000).rounded()))s"
    }

    /// "3m12s / ~4m" (elapsed / estimated total) for a running run, matching the mockup.
    public static func runningTiming(for run: Run, now: Date) -> String? {
        guard run.status == .running, let elapsed = run.elapsedMs(now: now) else { return nil }
        let elapsedText = formatDuration(ms: elapsed)
        if let estimate = run.estimatedDurationMs, estimate > 0 {
            return "\(elapsedText) / ~\(coarseDuration(ms: estimate))"
        }
        return elapsedText
    }
}
