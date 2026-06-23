import Foundation

/// A fake controller whose folders are described by a tree (folder path "" = root).
final class TreeJKClient: JKClient, @unchecked Sendable {
    let tree: [String: [JobRef]]
    init(tree: [String: [JobRef]]) { self.tree = tree }
    func listJobs(folder: String?, context: String?) async throws -> [JobRef] { tree[folder ?? ""] ?? [] }
    func contexts() async throws -> [JenkinsContext] { [] }
    func latestRun(jobPath: String, context: String?) async throws -> Run? { nil }
    func run(jobPath: String, build: Int, context: String?) async throws -> Run { throw JKError.notFound }
    func logTail(jobPath: String, build: Int, lines: Int, context: String?) async throws -> String { "" }
    func currentUsername(context: String?) async throws -> String? { nil }
}

/// A controller whose root listing fails (auth/connectivity), to test error propagation.
final class ThrowingJKClient: JKClient, @unchecked Sendable {
    let error: JKError
    init(_ error: JKError) { self.error = error }
    func listJobs(folder: String?, context: String?) async throws -> [JobRef] { throw error }
    func contexts() async throws -> [JenkinsContext] { [] }
    func latestRun(jobPath: String, context: String?) async throws -> Run? { nil }
    func run(jobPath: String, build: Int, context: String?) async throws -> Run { throw error }
    func logTail(jobPath: String, build: Int, lines: Int, context: String?) async throws -> String { "" }
    func currentUsername(context: String?) async throws -> String? { nil }
}

final class JobCrawlerTests: XCTestCase {
    private func folder(_ name: String, _ path: String) -> JobRef {
        JobRef(name: name, path: path, url: nil, isFolder: true, colorHint: "")
    }
    private func leaf(_ name: String, _ path: String) -> JobRef {
        JobRef(name: name, path: path, url: nil, isFolder: false, colorHint: "blue")
    }
    private func neverBuilt(_ name: String, _ path: String) -> JobRef {
        JobRef(name: name, path: path, url: nil, isFolder: false, colorHint: "")
    }

    func testCrawlFlattensTreeIntoLeafJobs() async {
        let tree: [String: [JobRef]] = [
            "": [folder("Datahub", "Datahub"), leaf("api-tests", "api-tests"),
                 folder("Pulsar", "Pulsar"), neverBuilt("lonely", "lonely")],
            "Datahub": [leaf("Datahub.Production.Build", "Datahub/Datahub.Production.Build"),
                        folder("sub", "Datahub/sub")],
            "Datahub/sub": [leaf("deep", "Datahub/sub/deep")],
            "Pulsar": [leaf("pulsar", "Pulsar/pulsar")],
            "lonely": [],   // color-less AND no children -> a never-built leaf job
        ]
        let jobs = (try? await JobCrawler(client: TreeJKClient(tree: tree)).crawl(context: nil)) ?? []
        let paths = Set(jobs.map(\.path))

        XCTAssertTrue(paths.contains("api-tests"))
        XCTAssertTrue(paths.contains("Datahub/Datahub.Production.Build"))
        XCTAssertTrue(paths.contains("Datahub/sub/deep"))      // recursed two levels
        XCTAssertTrue(paths.contains("Pulsar/pulsar"))
        XCTAssertTrue(paths.contains("lonely"))                // never-built leaf, not dropped
        XCTAssertFalse(paths.contains("Datahub"))              // folders aren't watchable leaves
        XCTAssertFalse(paths.contains("Datahub/sub"))
    }

    /// The whole point: after crawling, searching the flat index finds nested jobs.
    func testCrawlThenSearchFindsNestedJobs() async {
        let tree: [String: [JobRef]] = [
            "": [folder("Datahub", "Datahub")],
            "Datahub": [leaf("Datahub.Production.Build", "Datahub/Datahub.Production.Build"),
                        leaf("Datahub.Staging.BuildDeploy", "Datahub/Datahub.Staging.BuildDeploy")],
        ]
        let jobs = (try? await JobCrawler(client: TreeJKClient(tree: tree)).crawl(context: nil)) ?? []
        XCTAssertEqual(JobSearch.filter(jobs, query: "datahub", limit: 10).count, 2)
        XCTAssertEqual(JobSearch.filter(jobs, query: "datahub prod", limit: 10).map(\.name),
                       ["Datahub.Production.Build"])
    }

    func testCrawlThrowsWhenRootListingFails() async {
        do {
            _ = try await JobCrawler(client: ThrowingJKClient(.auth)).crawl(context: nil)
            XCTFail("expected crawl to throw when the root listing fails")
        } catch let error as JKError {
            XCTAssertEqual(error, .auth)
        } catch {
            XCTFail("expected a JKError, got \(error)")
        }
    }

    func testMaxDepthStopsRecursion() async {
        let tree: [String: [JobRef]] = [
            "": [folder("a", "a")],
            "a": [folder("b", "a/b")],
            "a/b": [leaf("deep", "a/b/deep")],
        ]
        // maxDepth 1: root(0) lists "a"(depth1 folder); depth1 < 1 is false -> "a" not recursed.
        let jobs = (try? await JobCrawler(client: TreeJKClient(tree: tree), maxDepth: 1).crawl(context: nil)) ?? []
        XCTAssertTrue(jobs.isEmpty)
    }
}
