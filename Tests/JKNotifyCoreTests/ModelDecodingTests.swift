import Foundation

final class ModelDecodingTests: XCTestCase {

    func testRunViewDecodesFinishedSuccess() throws {
        let run = Fixtures.run(Fixtures.runViewSuccess)
        XCTAssertEqual(run.number, 183)
        XCTAssertEqual(run.jobPath, "MyTest")
        XCTAssertEqual(run.status, .finished)
        XCTAssertEqual(run.result, .success)
        XCTAssertEqual(run.durationMs, 86537)
        XCTAssertNotNil(run.startTime)
        // A finished run reports no in-progress fraction.
        XCTAssertNil(run.progress(now: Date()))
    }

    func testRunListMissingItemsDecodesEmpty() throws {
        // A sparse controller (e.g. jenkins-dba) omits "items"; must not error.
        let list = try JSONDecoder().decode(RunList.self, from: Data(Fixtures.runListEmpty.utf8))
        XCTAssertTrue(list.items.isEmpty)
    }

    func testRunListUnwrapsItems() throws {
        let list = try JSONDecoder().decode(RunList.self, from: Data(Fixtures.runListSuccess.utf8))
        XCTAssertEqual(list.items.count, 1)
        XCTAssertEqual(list.items.first?.number, 183)
        XCTAssertEqual(list.items.first?.result, .success)
    }

    func testRunningRunHasNoResultAndComputesProgress() {
        let run = Fixtures.run(Fixtures.runRunning)
        XCTAssertEqual(run.status, .running)
        XCTAssertNil(run.result)
        let progress = run.progress(now: Date())
        XCTAssertNotNil(progress)
        // 40000 / 86537 ~= 0.46
        XCTAssertEqual(progress!, 0.462, accuracy: 0.01)
    }

    func testProgressNeverReaches100WhileRunning() {
        // Elapsed far exceeds the estimate -> clamp to 0.99, never "done".
        let json = """
        {"number":5,"status":"running","durationMs":999999,"estimatedDurationMs":1000}
        """
        let run = Fixtures.run(json)
        XCTAssertEqual(run.progress(now: Date()), 0.99)
    }

    func testFailureResultMaps() {
        let run = Fixtures.run(Fixtures.runFailure)
        XCTAssertEqual(run.status, .finished)
        XCTAssertEqual(run.result, .failure)
        XCTAssertFalse(run.result!.isGood)
    }

    func testUnknownStatusFallsBack() {
        let run = Fixtures.run(#"{"number":1,"status":"banana"}"#)
        XCTAssertEqual(run.status, .unknown)
    }

    func testDurationFormatting() {
        XCTAssertEqual(WatchEngine.formatDuration(ms: 86537), "1m26s")
        XCTAssertEqual(WatchEngine.formatDuration(ms: 45000), "45s")
        XCTAssertEqual(WatchEngine.formatDuration(ms: 124000), "2m04s")
    }

    func testRunningTimingShowsElapsedAndEstimate() {
        // Running build: 40s elapsed, ~4m estimate -> "40s / ~4m".
        let json = #"{"number":5,"status":"running","durationMs":40000,"estimatedDurationMs":240000}"#
        XCTAssertEqual(WatchEngine.runningTiming(for: Fixtures.run(json), now: Date()), "40s / ~4m")
    }

    func testRunningTimingWithoutEstimateShowsElapsedOnly() {
        let json = #"{"number":5,"status":"running","durationMs":192000}"#
        XCTAssertEqual(WatchEngine.runningTiming(for: Fixtures.run(json), now: Date()), "3m12s")
    }

    func testFinishedRunHasNoTiming() {
        XCTAssertNil(WatchEngine.runningTiming(for: Fixtures.run(Fixtures.runFailure), now: Date()))
    }

    func testRunningDetailShowsEstimatedRemaining() {
        // runRunning: 40s elapsed, ~86.5s estimate -> ~47s left.
        XCTAssertEqual(WatchEngine.detailText(for: Fixtures.run(Fixtures.runRunning), now: Date()), "~47s left")
    }

    func testRunningDetailWithoutEstimateIsGeneric() {
        let json = #"{"number":5,"status":"running","durationMs":40000}"#
        XCTAssertEqual(WatchEngine.detailText(for: Fixtures.run(json), now: Date()), "Running…")
    }
}
