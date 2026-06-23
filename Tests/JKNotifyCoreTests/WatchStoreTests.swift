import Foundation

final class WatchStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("jk-notify-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testRoundTrip() throws {
        let store = WatchStore(directory: tempDir)
        let watches = [
            Watch(jobPath: "team/app/deploy", context: "prod"),
            Watch(jobPath: "MyTest", pinnedBuild: 183),
        ]
        try store.save(watches)

        let loaded = WatchStore(directory: tempDir).load()
        XCTAssertEqual(loaded, watches)
        XCTAssertEqual(loaded.first?.label, "deploy")
        XCTAssertEqual(loaded.last?.pinnedBuild, 183)
    }

    func testMissingFileLoadsEmpty() {
        XCTAssertTrue(WatchStore(directory: tempDir).load().isEmpty)
    }

    func testCorruptFileIsTolerated() throws {
        let fileURL = tempDir.appendingPathComponent("watches.json")
        try Data("this is not json {{{".utf8).write(to: fileURL)
        XCTAssertTrue(WatchStore(directory: tempDir).load().isEmpty,
                      "a corrupt file must not crash startup")
    }
}
