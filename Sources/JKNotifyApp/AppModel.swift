import AppKit
import Combine
#if SPM_MODULE
import JKNotifyCore
#endif

/// Display row for one watch — what the SwiftUI views render. Pure data; the
/// view layer maps `status`/`result` to a symbol and color.
struct RowVM: Identifiable, Equatable {
    let id: String
    let label: String
    let jobPath: String
    let contextName: String?
    let buildNumber: Int?
    let status: RunStatus
    let result: BuildResult?
    let detail: String
    let progress: Double?
    let url: String?
    let errorMessage: String?
    let lastUpdated: Date?
    let triggeredBy: String?
    let timing: String?
    let isLoading: Bool   // no snapshot yet -> first fetch in progress

    init(watch: Watch, snapshot: WatchSnapshot?) {
        isLoading = (snapshot == nil)
        id = watch.id
        label = watch.label
        jobPath = watch.jobPath
        contextName = watch.context
        buildNumber = snapshot?.buildNumber
        status = snapshot?.status ?? .unknown
        result = snapshot?.result
        detail = snapshot?.detail ?? "Waiting…"
        progress = snapshot?.progress
        url = snapshot?.url
        errorMessage = snapshot?.errorMessage
        lastUpdated = snapshot?.lastUpdated
        triggeredBy = snapshot?.triggeredByUserId
        timing = snapshot?.timing
    }
}

/// Owns the engine, the poll loop, and the observable state the UI binds to.
/// `@MainActor` so that every `await` on the (non-isolated) `JKClient` resumes here,
/// keeping `engine.ingest` — and the `@Published` updates it triggers — on the main thread.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var rows: [RowVM] = []
    @Published private(set) var contexts: [JenkinsContext] = []
    @Published var globalError: String?
    @Published var alwaysOn = false {
        didSet { panel?.setAlwaysOnTop(alwaysOn) }
    }
    @Published var showAddSheet = false
    @Published var showSettings = false
    @Published private(set) var indexing = false   // background crawl for the shown cluster
    @Published var expandedRowID: String?
    @Published var ranByMeOnly = false
    @Published private(set) var currentUserId: String?
    @Published var settings: Settings = .default {
        didSet { settingsStore.save(settings); applySettings() }
    }
    private let settingsStore = SettingsStore()

    // Launch-at-login state mirrors the real OS registration (SMAppService), not a stored
    // preference — the switch must never show an optimistic "on" the system didn't grant.
    @Published private(set) var launchAtLoginEnabled = LoginItem.isEnabled
    @Published private(set) var launchAtLoginNeedsApproval = LoginItem.needsApproval

    // Add-a-job live search
    @Published private(set) var searchResults: [JobRef] = []
    @Published private(set) var searchBusy = false
    @Published private(set) var searchError: String?
    private var jobCatalog: [JobRef] = []
    private var lastSearchQuery = ""
    private var lastSearchContext: String?
    /// Persisted, crawled flat job index per cluster — search filters this in memory.
    private var index = JobIndex()
    private let indexStore = JobIndexStore()
    private lazy var crawler = JobCrawler(client: client)
    private var indexTask: Task<Void, Never>?
    private var crawlingClusters = Set<String>()
    private static let indexMaxAge: TimeInterval = 30 * 60          // re-crawl a cluster if older
    private static let indexRefreshNanos: UInt64 = 30 * 60 * 1_000_000_000

    let engine: WatchEngine
    private let client: JKClient
    private let notifier = Notifier()
    private let store: WatchStore
    private let snapshotStore = SnapshotStore()
    private var pollTask: Task<Void, Never>?

    weak var panel: PanelController?

    var activeContextName: String? { contexts.first(where: { $0.isActive })?.name }

    /// Whether a row's latest run was triggered by the current user.
    private func isMine(_ row: RowVM) -> Bool {
        guard let me = currentUserId, let by = row.triggeredBy else { return false }
        return by.caseInsensitiveCompare(me) == .orderedSame
    }

    /// Rows to show, honoring the "Ran by me" filter. The filter is a no-op until we
    /// know who "me" is (currentUserId), so it never hides everything by surprise.
    var displayedRows: [RowVM] {
        guard ranByMeOnly, currentUserId != nil else { return rows }
        return rows.filter(isMine)
    }

    /// "showing N of M" for the filter banner.
    var ranByMeCount: Int { rows.filter(isMine).count }
    var totalCount: Int { rows.count }

    init(client: JKClient = JKProcessClient(), store: WatchStore = WatchStore()) {
        self.client = client
        self.store = store
        self.engine = WatchEngine(client: client)
        engine.onFinished = { [weak self] event in
            Task { @MainActor in self?.handleFinished(event) }
        }
    }

    // MARK: - Lifecycle

    func start() {
        settings = settingsStore.load()         // triggers applySettings()
        alwaysOn = settings.alwaysOnByDefault
        engine.setWatches(store.load())
        engine.seed(snapshotStore.load())       // show last-known job state instantly (no "Loading…")
        index = indexStore.load()               // instant search from the persisted index
        refresh()
        Task { await self.loadContexts() }
        Task { await self.loadCurrentUser() }
        startPolling()
        startIndexing()

        // Smoke-test the finish alert (sound + surface) without waiting for a real build.
        if ProcessInfo.processInfo.environment["JKNOTIFY_TEST_PING"] == "1" {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self.handleFinished(FinishedEvent(watchID: "test", jobPath: "test",
                                                   label: "Test job", buildNumber: 1, result: .success))
            }
        }
    }

    func stop() { pollTask?.cancel(); indexTask?.cancel() }

    /// Whether the cursor is currently over the floating panel. Tracked so opacity
    /// changes (slider, hover) stay consistent regardless of which one fires first.
    private var panelHovering = false

    /// Apply settings to the live app: window opacity, sound, and which results notify.
    private func applySettings() {
        panel?.setOpacity(effectiveOpacity)
        notifier.soundEnabled = settings.soundEnabled
        notifier.successSoundName = settings.soundName
        notifier.resultsToNotify = settings.notifyOnlyFailures
            ? [.failure, .unstable, .aborted, .notBuilt]
            : [.success, .failure, .unstable, .aborted, .notBuilt]
    }

    /// The opacity the window should show right now: fully opaque while hovered (when
    /// the setting is on), otherwise the configured opacity.
    private var effectiveOpacity: Double {
        (settings.opaqueOnHover && panelHovering) ? 1.0 : settings.opacity
    }

    /// Called by the panel as the cursor enters/leaves it, to drive opaque-on-hover.
    func panelHoverChanged(_ isHovering: Bool) {
        panelHovering = isHovering
        guard settings.opaqueOnHover else { return }
        panel?.setOpacity(effectiveOpacity, animated: true)
    }

    /// Play a one-off preview of a system sound (used when picking the Ting sound).
    func previewSound(_ name: String) {
        NSSound(named: NSSound.Name(name))?.play()
    }

    /// Toggle "Open at login". After the attempt we re-read the real system status, so the
    /// UI switch reflects what actually happened (e.g. snapping back to off, or surfacing
    /// the "needs approval" hint) rather than an optimistic value.
    func setLaunchAtLogin(_ enabled: Bool) {
        LoginItem.setEnabled(enabled)
        refreshLoginItemStatus()
    }

    /// Re-sync the published login-item state from the OS. The user can change it in System
    /// Settings behind our back, so this is called when the Settings sheet appears.
    func refreshLoginItemStatus() {
        launchAtLoginEnabled = LoginItem.isEnabled
        launchAtLoginNeedsApproval = LoginItem.needsApproval
    }

    /// The system sounds offered in Settings.
    var availableSounds: [String] { SystemSound.available }

    /// Background indexing: crawl any cluster whose persisted index is missing or stale,
    /// then refresh on an interval. The persisted index means startup search is instant
    /// and we don't re-crawl on every launch.
    private func startIndexing() {
        indexTask?.cancel()
        indexTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshStaleIndexes()
                try? await Task.sleep(nanoseconds: AppModel.indexRefreshNanos)
            }
        }
    }

    private func refreshStaleIndexes() async {
        if contexts.isEmpty { await loadContexts() }
        let now = Date()
        for ctx in contexts where index.isStale(ctx.name, maxAge: AppModel.indexMaxAge, now: now) {
            if Task.isCancelled { return }
            await crawlAndStore(cluster: ctx.name, context: ctx.name)
        }
    }

    /// Crawl one cluster's full job tree, update the in-memory index, and persist it.
    /// Returns a `JKError` if the cluster's root listing failed (so callers can surface it).
    @discardableResult
    private func crawlAndStore(cluster: String, context: String?) async -> JKError? {
        guard !crawlingClusters.contains(cluster) else { return nil }
        crawlingClusters.insert(cluster)
        defer { crawlingClusters.remove(cluster) }
        do {
            let jobs = try await crawler.crawl(context: context)
            guard !Task.isCancelled else { return nil }
            index.set(jobs, for: cluster, at: Date())
            try? indexStore.save(index)
            Log.search("indexed \(cluster): \(jobs.count) jobs")
            // If the add sheet is showing this cluster, refresh its results live.
            if catalogKey(lastSearchContext) == cluster {
                jobCatalog = jobs
                if !lastSearchQuery.isEmpty { updateSearch(query: lastSearchQuery, context: lastSearchContext) }
            }
            return nil
        } catch let error as JKError {
            Log.search("crawl \(cluster) failed: \(error.userMessage)")
            return error
        } catch {
            Log.search("crawl \(cluster) failed: \(error.localizedDescription)")
            return .launchFailed(error.localizedDescription)
        }
    }

    /// The index key for a search context: the explicit context, else the active context's
    /// real name. nil when no active context is known yet (never the literal "active",
    /// which would pollute the index and mismatch per-name crawls).
    private func catalogKey(_ context: String?) -> String? { context ?? activeContextName }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOnce()
                let seconds = UInt64(max(1, self.settings.pollIntervalSeconds))
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            }
        }
    }

    /// Poll every watch once. Each `await` resumes on the main actor, so `ingest`
    /// (and the notify/refresh it can trigger) runs on the main thread.
    func pollOnce() async {
        let watches = engine.watches
        let now = Date()
        let client = self.client
        // Poll concurrently (sliding window, capped) instead of one-at-a-time — sequential
        // polling of N jobs took N×~2s. Rows update as each result arrives.
        await withTaskGroup(of: (Watch, Result<Run?, JKError>).self) { group in
            var next = 0
            let limit = min(8, watches.count)
            while next < limit { let w = watches[next]; group.addTask { await AppModel.fetch(w, client: client) }; next += 1 }
            for await (watch, result) in group {
                switch result {
                case .success(let run):
                    engine.ingest(run, error: nil, for: watch, now: now)
                case .failure(let error):
                    Log.poll("poll \(watch.jobPath) failed: \(error.userMessage)")
                    engine.ingest(nil, error: error, for: watch, now: now)
                }
                refresh()
                if next < watches.count { let w = watches[next]; group.addTask { await AppModel.fetch(w, client: client) }; next += 1 }
            }
        }
        refresh()
        try? snapshotStore.save(engine.snapshots)   // persist for instant-on-launch next time
    }

    /// Fetch one watch's latest run off the main actor. `run ls` omits estimatedDurationMs
    /// (needed for the % bar / ETA), so a running build is enriched with `run view`.
    private static func fetch(_ watch: Watch, client: JKClient) async -> (Watch, Result<Run?, JKError>) {
        do {
            var run: Run?
            if let pinned = watch.pinnedBuild {
                run = try await client.run(jobPath: watch.jobPath, build: pinned, context: watch.context)
            } else {
                run = try await client.latestRun(jobPath: watch.jobPath, context: watch.context)
            }
            if let r = run, r.status == .running, r.estimatedDurationMs == nil,
               let detailed = try? await client.run(jobPath: watch.jobPath, build: r.number, context: watch.context) {
                run = detailed
            }
            return (watch, .success(run))
        } catch let error as JKError {
            return (watch, .failure(error))
        } catch {
            return (watch, .failure(.launchFailed(error.localizedDescription)))
        }
    }

    func loadCurrentUser() async {
        currentUserId = try? await client.currentUsername(context: nil)
    }

    func loadContexts() async {
        do {
            contexts = try await client.contexts()
            globalError = nil
        } catch let error as JKError {
            globalError = error.userMessage
        } catch {
            globalError = error.localizedDescription
        }
    }

    // MARK: - Watch management

    func addWatch(jobPath: String, context: String?) {
        let trimmed = jobPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        engine.add(Watch(jobPath: trimmed, context: context ?? activeContextName))
        persist()
        refresh()
        Task { await self.pollOnce() }   // immediate feedback for the new row
    }

    func removeWatch(id: String) {
        engine.remove(id: id)
        persist()
        refresh()
    }

    func openInBrowser(_ urlString: String?) {
        guard let urlString, let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Add-a-job search (instant, over the persisted flat index)

    /// Open a search session for a cluster. Serves the persisted index instantly; if the
    /// cluster has never been indexed, kicks off a crawl (showing an "indexing" state).
    func beginSearchSession(context: String?) async {
        // Resolve contexts first so "Active" maps to the real cluster name — otherwise
        // catalogKey() falls back to "active", misses the persisted index, and re-crawls.
        if contexts.isEmpty { await loadContexts() }
        lastSearchContext = context
        searchResults = []; searchError = nil
        guard let key = catalogKey(context) else {
            jobCatalog = []; searchBusy = false
            searchError = "No active Jenkins context — run jk auth login."
            return
        }
        jobCatalog = index.jobs(for: key)
        if jobCatalog.isEmpty {
            // Not indexed yet: crawl the full tree in the background (it'll swap in the
            // complete index when done), and meanwhile fall back to a fast live `jk job ls`
            // of the root so the user can search immediately.
            indexing = true
            Task { [weak self] in
                let error = await self?.crawlAndStore(cluster: key, context: context)
                guard let self, self.catalogKey(self.lastSearchContext) == key else { return }
                self.indexing = false
                if let error, self.index.jobs(for: key).isEmpty { self.searchError = error.userMessage }
            }
            searchBusy = true
            do {
                let root = try await client.listJobs(folder: nil, context: context)
                if catalogKey(lastSearchContext) == key, index.jobs(for: key).isEmpty {
                    jobCatalog = root   // partial fallback while the deep crawl runs
                }
                searchError = nil
            } catch let error as JKError {
                searchError = error.userMessage
            } catch {
                searchError = error.localizedDescription
            }
            searchBusy = false
        } else {
            indexing = false
        }
        if !lastSearchQuery.isEmpty {
            updateSearch(query: lastSearchQuery, context: context)
        }
    }

    /// Filter the cluster's flat index in memory — instant, accurate, case-insensitive.
    func updateSearch(query: String, context: String?) {
        lastSearchQuery = query
        lastSearchContext = context
        searchError = nil
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else { searchResults = []; return }
        searchResults = JobSearch.filter(jobCatalog, query: trimmed, limit: 12)
        Log.search("filter \"\(trimmed)\" over \(jobCatalog.count) indexed -> \(searchResults.count)")
    }

    func endSearchSession() {
        searchResults = []; searchError = nil; searchBusy = false
        lastSearchQuery = ""
    }

    /// Fetch the tail of a run's console log for the expanded detail view.
    func fetchLog(jobPath: String, build: Int?, context: String?) async -> String {
        guard let build else { return "No build yet." }
        do {
            // jk has no server-side tail, so we fetch the console and keep a bounded
            // tail (the view shows the last 10 by default, all of this on "Show all").
            let raw = try await client.logTail(jobPath: jobPath, build: build, lines: 2000, context: context)
            let clean = AppModel.sanitizeLog(raw)
            return clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(no console output)" : clean
        } catch let error as JKError {
            return error.userMessage
        } catch {
            return error.localizedDescription
        }
    }

    /// Strip Jenkins console noise: hidden annotation blocks (ESC[8m … ESC[0m) and
    /// ANSI color/CSI codes, so the drilldown log reads cleanly.
    private static func sanitizeLog(_ raw: String) -> String {
        var text = raw.replacingOccurrences(
            of: "\u{1B}\\[8m.*?\u{1B}\\[0m", with: "", options: .regularExpression)
        text = text.replacingOccurrences(
            of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
        return text
    }

    // MARK: - Internals

    private func handleFinished(_ event: FinishedEvent) {
        Log.app("finished \(event.label) #\(event.buildNumber ?? 0) \(event.result.rawValue)")
        notifier.notify(event)          // Ting! (sound) + Notification Center banner
        panel?.surface()                // bring the floating window forward
        NSApplication.shared.requestUserAttention(.criticalRequest)
    }

    private func persist() { try? store.save(engine.watches) }

    private func refresh() {
        rows = engine.watches.map { RowVM(watch: $0, snapshot: engine.snapshots[$0.id]) }
    }

    /// Worst-state summary for the menu-bar icon.
    var aggregate: Aggregate {
        var running = 0, failed = 0, errored = 0, succeeded = 0
        for row in rows {
            if row.errorMessage != nil { errored += 1 }
            switch row.status {
            case .running, .queued: running += 1
            case .finished:
                if row.result?.isGood == true { succeeded += 1 } else { failed += 1 }
            case .unknown: break
            }
        }
        return Aggregate(running: running, failed: failed, errored: errored,
                         succeeded: succeeded, total: rows.count)
    }

    struct Aggregate {
        let running, failed, errored, succeeded, total: Int
    }
}
