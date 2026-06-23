import Foundation

final class JobSearchTests: XCTestCase {
    private func job(_ name: String, path: String? = nil) -> JobRef {
        JobRef(name: name, path: path ?? name, url: nil, isFolder: false)
    }

    /// Regression: drilling into a folder passes an empty query; Swift's
    /// `"x".contains("")` is false, so an empty needle must return everything.
    func testEmptyQueryReturnsAllChildren() {
        let jobs = [job("pulsar"), job("kafka")]
        XCTAssertEqual(JobSearch.filter(jobs, query: "", limit: 10).count, 2)
    }

    func testSubstringMatchesAlphabetically() {
        let jobs = [job("deploy-web"), job("deploy-api"), job("lint")]
        XCTAssertEqual(JobSearch.filter(jobs, query: "deploy", limit: 10).map(\.name),
                       ["deploy-api", "deploy-web"])
    }

    func testPrefixMatchesRankAboveSubstring() {
        let jobs = [job("nightly-deploy"), job("deploy-web")]
        XCTAssertEqual(JobSearch.filter(jobs, query: "deploy", limit: 10).first?.name, "deploy-web")
    }

    func testCaseInsensitive() {
        XCTAssertEqual(JobSearch.filter([job("MyTest")], query: "mytest", limit: 10).count, 1)
    }

    func testRespectsLimit() {
        let jobs = (0..<20).map { job("job\($0)") }
        XCTAssertEqual(JobSearch.filter(jobs, query: "job", limit: 5).count, 5)
    }

    func testNoMatchIsEmpty() {
        XCTAssertTrue(JobSearch.filter([job("alpha")], query: "zzz", limit: 10).isEmpty)
    }

    // MARK: - Flat-index path matching (crawled jobs carry full paths)

    func testMatchesOnFullPathNotJustName() {
        let job = job("Datahub.Production.Build", path: "Datahub/Datahub.Production.Build")
        // Typing the folder name finds the nested job.
        XCTAssertEqual(JobSearch.filter([job], query: "datahub", limit: 10).count, 1)
        // Typing a word from the leaf finds it too.
        XCTAssertEqual(JobSearch.filter([job], query: "production", limit: 10).count, 1)
    }

    func testTokensAreAndedAcrossThePath() {
        let prod = job("Datahub.Production.Build", path: "Datahub/Datahub.Production.Build")
        let staging = job("Datahub.Staging.BuildDeploy", path: "Datahub/Datahub.Staging.BuildDeploy")
        // "datahub prod" matches only the production one (both tokens present).
        let r = JobSearch.filter([prod, staging], query: "datahub prod", limit: 10)
        XCTAssertEqual(r.map(\.name), ["Datahub.Production.Build"])
    }

    func testSlashIsTreatedAsTokenSeparator() {
        let job = job("Datahub.Production.Build", path: "Datahub/Datahub.Production.Build")
        // "datahub/prod" (folder-style) finds it via tokenization, not literal substring.
        XCTAssertEqual(JobSearch.filter([job], query: "Datahub/prod", limit: 10).count, 1)
    }
}
