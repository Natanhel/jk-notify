import Foundation

/// Scriptable fake: hand it a sequence of results per job path and it returns them
/// in order as `latestRun` is called, so poll sequences are fully deterministic.
final class FakeJKClient: JKClient, @unchecked Sendable {
    enum Reply { case run(Run), none, error(JKError) }
    var latestByPath: [String: [Reply]] = [:]
    var contextsValue: [JenkinsContext] = []

    func contexts() async throws -> [JenkinsContext] { contextsValue }

    func latestRun(jobPath: String, context: String?) async throws -> Run? {
        guard var queue = latestByPath[jobPath], !queue.isEmpty else { return nil }
        let next = queue.removeFirst()
        latestByPath[jobPath] = queue
        switch next {
        case .run(let run): return run
        case .none: return nil
        case .error(let error): throw error
        }
    }

    func run(jobPath: String, build: Int, context: String?) async throws -> Run {
        guard let run = try await latestRun(jobPath: jobPath, context: context) else { throw JKError.notFound }
        return run
    }

    func logTail(jobPath: String, build: Int, lines: Int, context: String?) async throws -> String { "" }
    func listJobs(folder: String?, context: String?) async throws -> [JobRef] { [] }
    func currentUsername(context: String?) async throws -> String? { nil }
}

final class WatchEngineTests: XCTestCase {

    private func makeEngine() -> (WatchEngine, [FinishedEvent]) {
        let engine = WatchEngine(client: FakeJKClient())
        return (engine, [])
    }

    func testRunningThenFinishedFiresExactlyOnce() {
        let engine = WatchEngine(client: FakeJKClient())
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        let watch = Watch(jobPath: "MyTest")

        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 0, "running build should not notify")

        engine.ingest(Fixtures.run(Fixtures.runFailure), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 1, "completion should notify once")
        XCTAssertEqual(events.first?.result, .failure)
        XCTAssertEqual(events.first?.buildNumber, 184)

        // Polling again after completion must not re-fire.
        engine.ingest(Fixtures.run(Fixtures.runFailure), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 1, "must not re-notify for the same finished build")
    }

    func testAddingWatchOnAlreadyFinishedBuildIsSilent() {
        let engine = WatchEngine(client: FakeJKClient())
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        let watch = Watch(jobPath: "MyTest")

        // First observation is already finished -> historical, no Ting.
        engine.ingest(Fixtures.run(Fixtures.runViewSuccess), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 0)
        XCTAssertEqual(engine.snapshots[watch.id]?.result, .success)
    }

    func testNewBuildAfterFinishReArmsAndNotifies() {
        let engine = WatchEngine(client: FakeJKClient())
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        let watch = Watch(jobPath: "MyTest")

        // Seen finished on #183 (historical, silent).
        engine.ingest(Fixtures.run(Fixtures.runViewSuccess), error: nil, for: watch, now: Date())
        // #184 starts running.
        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 0)
        // #184 finishes -> notify.
        engine.ingest(Fixtures.run(Fixtures.runFailure), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.buildNumber, 184)
    }

    func testErrorDoesNotNotifyButSurfacesMessageAndKeepsEdge() {
        let engine = WatchEngine(client: FakeJKClient())
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        let watch = Watch(jobPath: "MyTest")

        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: watch, now: Date())
        // Transient connectivity blip.
        engine.ingest(nil, error: .connectivity, for: watch, now: Date())
        XCTAssertEqual(events.count, 0)
        XCTAssertEqual(engine.snapshots[watch.id]?.errorMessage, "Can't reach Jenkins")

        // Recovers and the build we were tracking is now finished -> still notifies.
        engine.ingest(Fixtures.run(Fixtures.runFailure), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 1, "completion edge survives a transient error")
        XCTAssertNil(engine.snapshots[watch.id]?.errorMessage, "error clears on a good poll")
    }

    func testMultipleWatchesAreIsolated() {
        let engine = WatchEngine(client: FakeJKClient())
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        let a = Watch(jobPath: "JobA")
        let b = Watch(jobPath: "JobB")

        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: a, now: Date())
        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: b, now: Date())
        // Only A finishes.
        engine.ingest(Fixtures.run(Fixtures.runFailure), error: nil, for: a, now: Date())

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.jobPath, "JobA")
        XCTAssertEqual(engine.snapshots[b.id]?.status, .running)
    }

    func testPollAllUsesClientAndUpdatesSnapshots() async {
        let fake = FakeJKClient()
        fake.latestByPath = ["MyTest": [.run(Fixtures.run(Fixtures.runRunning)),
                                        .run(Fixtures.run(Fixtures.runFailure))]]
        let engine = WatchEngine(client: fake)
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        engine.setWatches([Watch(jobPath: "MyTest")])

        await engine.pollAll(now: Date())   // running
        XCTAssertEqual(engine.snapshots.values.first?.status, .running)
        XCTAssertEqual(events.count, 0)

        await engine.pollAll(now: Date())   // finished -> notify
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.result, .failure)
    }

    func testSeedSuppressesSpuriousNotificationOnLaunch() {
        let engine = WatchEngine(client: FakeJKClient())
        var events: [FinishedEvent] = []
        engine.onFinished = { events.append($0) }
        let watch = Watch(jobPath: "MyTest")
        engine.setWatches([watch])
        // As if restored from disk: build 183 already finished SUCCESS last session.
        engine.seed([watch.id: WatchSnapshot(status: .finished, result: .success, buildNumber: 183, lastUpdated: Date())])
        // First poll sees the same finished build -> must NOT re-notify.
        engine.ingest(Fixtures.run(Fixtures.runViewSuccess), error: nil, for: watch, now: Date())
        XCTAssertEqual(events.count, 0)
    }

    func testRunningSnapshotCarriesTiming() {
        let engine = WatchEngine(client: FakeJKClient())
        let watch = Watch(jobPath: "MyTest")
        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: watch, now: Date())
        // runRunning: 40s elapsed, ~86.5s estimate -> "40s / ~1m".
        XCTAssertEqual(engine.snapshots[watch.id]?.timing, "40s / ~1m")
    }

    func testRemovingWatchDropsItsSnapshot() {
        let engine = WatchEngine(client: FakeJKClient())
        let watch = Watch(jobPath: "MyTest")
        engine.setWatches([watch])
        engine.ingest(Fixtures.run(Fixtures.runRunning), error: nil, for: watch, now: Date())
        XCTAssertNotNil(engine.snapshots[watch.id])

        engine.remove(id: watch.id)
        XCTAssertNil(engine.snapshots[watch.id])
        XCTAssertTrue(engine.watches.isEmpty)
    }
}
