import Foundation

final class SnapshotStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("jk-snap-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testRoundTrip() throws {
        let store = SnapshotStore(directory: tempDir)
        let snapshot = WatchSnapshot(status: .finished, result: .success, buildNumber: 183,
                                     url: "https://x/183", detail: "Passed · 1m26s",
                                     lastUpdated: Date(timeIntervalSince1970: 1_700_000_000),
                                     triggeredByUserId: "danny.p")
        try store.save(["w1": snapshot])
        XCTAssertEqual(SnapshotStore(directory: tempDir).load()["w1"], snapshot)
    }

    func testMissingFileIsEmpty() {
        XCTAssertTrue(SnapshotStore(directory: tempDir).load().isEmpty)
    }

    func testCorruptFileIsTolerated() throws {
        try Data("nope".utf8).write(to: tempDir.appendingPathComponent("snapshots.json"))
        XCTAssertTrue(SnapshotStore(directory: tempDir).load().isEmpty)
    }
}
