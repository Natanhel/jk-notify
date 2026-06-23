import Foundation

final class JobIndexStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("jk-index-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func job(_ name: String) -> JobRef { JobRef(name: name, path: "f/\(name)", url: nil, isFolder: false) }

    func testRoundTripPersistsIndex() throws {
        let store = JobIndexStore(directory: tempDir)
        var index = JobIndex()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        index.set([job("a"), job("b")], for: "prod", at: now)
        try store.save(index)

        let loaded = JobIndexStore(directory: tempDir).load()
        XCTAssertEqual(loaded.jobs(for: "prod").map(\.name), ["a", "b"])
        XCTAssertEqual(loaded.clusters["prod"]?.updatedAt, now)
    }

    func testMissingFileIsEmpty() {
        XCTAssertTrue(JobIndexStore(directory: tempDir).load().clusters.isEmpty)
    }

    func testCorruptFileIsTolerated() throws {
        try Data("not json".utf8).write(to: tempDir.appendingPathComponent("job-index.json"))
        XCTAssertTrue(JobIndexStore(directory: tempDir).load().clusters.isEmpty)
    }

    func testStalenessByAge() {
        var index = JobIndex()
        let now = Date()
        index.set([job("a")], for: "prod", at: now.addingTimeInterval(-3600))   // 1h old
        XCTAssertTrue(index.isStale("prod", maxAge: 1800, now: now))             // > 30m -> stale
        XCTAssertFalse(index.isStale("prod", maxAge: 7200, now: now))            // < 2h -> fresh
        XCTAssertTrue(index.isStale("unknown", maxAge: 7200, now: now))          // missing -> stale
    }
}
