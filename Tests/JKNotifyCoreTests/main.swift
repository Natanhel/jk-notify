import Foundation

// Explicit test runner (no reflection): lists every test so it works under plain
// `swiftc`. Sync tests run directly; the one async test is bridged with a semaphore.

func runSync(_ name: String, _ body: () throws -> Void) {
    do { try body() } catch { TestReporter.fail("\(name) threw: \(error)") }
}

/// Runs setUp / test / tearDown around a fresh case instance (mirrors XCTest).
func runCase<C: XCTestCase>(_ name: String, _ make: () -> C, _ body: (C) throws -> Void) {
    let testCase = make()
    do {
        try testCase.setUpWithError()
        try body(testCase)
        try testCase.tearDownWithError()
    } catch {
        TestReporter.fail("\(name) threw: \(error)")
    }
}

func runAsync(_ name: String, _ body: @escaping () async -> Void) {
    let semaphore = DispatchSemaphore(value: 0)
    Task { await body(); semaphore.signal() }
    semaphore.wait()
}

// MARK: - ModelDecodingTests
runCase("ModelDecoding.runViewSuccess", { ModelDecodingTests() }) { try $0.testRunViewDecodesFinishedSuccess() }
runCase("ModelDecoding.runListUnwraps", { ModelDecodingTests() }) { try $0.testRunListUnwrapsItems() }
runCase("ModelDecoding.runListMissingItems", { ModelDecodingTests() }) { try $0.testRunListMissingItemsDecodesEmpty() }
runCase("ModelDecoding.runningProgress", { ModelDecodingTests() }) { $0.testRunningRunHasNoResultAndComputesProgress() }
runCase("ModelDecoding.progressClamp", { ModelDecodingTests() }) { $0.testProgressNeverReaches100WhileRunning() }
runCase("ModelDecoding.failureMaps", { ModelDecodingTests() }) { $0.testFailureResultMaps() }
runCase("ModelDecoding.unknownStatus", { ModelDecodingTests() }) { $0.testUnknownStatusFallsBack() }
runCase("ModelDecoding.duration", { ModelDecodingTests() }) { $0.testDurationFormatting() }
runCase("ModelDecoding.runTimingFull", { ModelDecodingTests() }) { $0.testRunningTimingShowsElapsedAndEstimate() }
runCase("ModelDecoding.runTimingNoEst", { ModelDecodingTests() }) { $0.testRunningTimingWithoutEstimateShowsElapsedOnly() }
runCase("ModelDecoding.finishedNoTiming", { ModelDecodingTests() }) { $0.testFinishedRunHasNoTiming() }
runCase("ModelDecoding.runRemaining", { ModelDecodingTests() }) { $0.testRunningDetailShowsEstimatedRemaining() }
runCase("ModelDecoding.runRemainingGeneric", { ModelDecodingTests() }) { $0.testRunningDetailWithoutEstimateIsGeneric() }

// MARK: - JKErrorMappingTests
runCase("JKError.exitCodes", { JKErrorMappingTests() }) { $0.testExitCodesMapToTypedErrors() }
runCase("JKError.otherCode", { JKErrorMappingTests() }) { $0.testUnmappedExitCodeIsOther() }
runCase("JKError.authMessage", { JKErrorMappingTests() }) { $0.testAuthErrorMessageDirectsToLogin() }
runCase("JKError.connectivityMessage", { JKErrorMappingTests() }) { $0.testConnectivityMessageIsPlain() }

// MARK: - WatchEngineTests
runCase("WatchEngine.fireOnce", { WatchEngineTests() }) { $0.testRunningThenFinishedFiresExactlyOnce() }
runCase("WatchEngine.silentOnHistorical", { WatchEngineTests() }) { $0.testAddingWatchOnAlreadyFinishedBuildIsSilent() }
runCase("WatchEngine.reArm", { WatchEngineTests() }) { $0.testNewBuildAfterFinishReArmsAndNotifies() }
runCase("WatchEngine.errorSurfaced", { WatchEngineTests() }) { $0.testErrorDoesNotNotifyButSurfacesMessageAndKeepsEdge() }
runCase("WatchEngine.isolated", { WatchEngineTests() }) { $0.testMultipleWatchesAreIsolated() }
runCase("WatchEngine.seedSuppressesNotify", { WatchEngineTests() }) { $0.testSeedSuppressesSpuriousNotificationOnLaunch() }
runCase("WatchEngine.runningTiming", { WatchEngineTests() }) { $0.testRunningSnapshotCarriesTiming() }

// MARK: - SnapshotStoreTests
runCase("SnapshotStore.roundTrip", { SnapshotStoreTests() }) { try $0.testRoundTrip() }
runCase("SnapshotStore.missing", { SnapshotStoreTests() }) { $0.testMissingFileIsEmpty() }
runCase("SnapshotStore.corrupt", { SnapshotStoreTests() }) { try $0.testCorruptFileIsTolerated() }
runCase("WatchEngine.removeDropsSnapshot", { WatchEngineTests() }) { $0.testRemovingWatchDropsItsSnapshot() }
runAsync("WatchEngine.pollAll") { await WatchEngineTests().testPollAllUsesClientAndUpdatesSnapshots() }

// MARK: - JobSearchTests
runCase("JobSearch.emptyReturnsAll", { JobSearchTests() }) { $0.testEmptyQueryReturnsAllChildren() }
runCase("JobSearch.substringAlpha", { JobSearchTests() }) { $0.testSubstringMatchesAlphabetically() }
runCase("JobSearch.prefixRanks", { JobSearchTests() }) { $0.testPrefixMatchesRankAboveSubstring() }
runCase("JobSearch.caseInsensitive", { JobSearchTests() }) { $0.testCaseInsensitive() }
runCase("JobSearch.limit", { JobSearchTests() }) { $0.testRespectsLimit() }
runCase("JobSearch.noMatch", { JobSearchTests() }) { $0.testNoMatchIsEmpty() }

// MARK: - RunCauseTests (Ran by me)
runCase("RunCause.runView", { RunCauseTests() }) { $0.testRunViewCauseUserId() }
runCase("RunCause.runLsSelect", { RunCauseTests() }) { $0.testRunListSelectCausesUserId() }
runCase("RunCause.timerNoUser", { RunCauseTests() }) { $0.testTimerCauseHasNoUser() }
runCase("RunCause.noCauses", { RunCauseTests() }) { $0.testRunWithoutCausesIsNil() }

runCase("JobSearch.pathMatch", { JobSearchTests() }) { $0.testMatchesOnFullPathNotJustName() }
runCase("JobSearch.tokenAnd", { JobSearchTests() }) { $0.testTokensAreAndedAcrossThePath() }
runCase("JobSearch.slashSeparator", { JobSearchTests() }) { $0.testSlashIsTreatedAsTokenSeparator() }

// MARK: - JobIndexStoreTests
runCase("JobIndexStore.roundTrip", { JobIndexStoreTests() }) { try $0.testRoundTripPersistsIndex() }
runCase("JobIndexStore.missing", { JobIndexStoreTests() }) { $0.testMissingFileIsEmpty() }
runCase("JobIndexStore.corrupt", { JobIndexStoreTests() }) { try $0.testCorruptFileIsTolerated() }
runCase("JobIndexStore.staleness", { JobIndexStoreTests() }) { $0.testStalenessByAge() }

// MARK: - JobCrawlerTests
runAsync("JobCrawler.flatten") { await JobCrawlerTests().testCrawlFlattensTreeIntoLeafJobs() }
runAsync("JobCrawler.searchNested") { await JobCrawlerTests().testCrawlThenSearchFindsNestedJobs() }
runAsync("JobCrawler.maxDepth") { await JobCrawlerTests().testMaxDepthStopsRecursion() }
runAsync("JobCrawler.rootErrorThrows") { await JobCrawlerTests().testCrawlThrowsWhenRootListingFails() }

// MARK: - SettingsStoreTests
runCase("SettingsStore.defaults", { SettingsStoreTests() }) { $0.testDefaultsWhenNothingSaved() }
runCase("SettingsStore.roundTrip", { SettingsStoreTests() }) { $0.testRoundTrip() }
runCase("SettingsStore.opacityClamp", { SettingsStoreTests() }) { $0.testOpacityIsClampedOnLoad() }
runCase("SettingsStore.pollFallback", { SettingsStoreTests() }) { $0.testInvalidPollIntervalFallsBack() }
runCase("SettingsStore.soundFallback", { SettingsStoreTests() }) { $0.testEmptySoundNameFallsBack() }
runCase("SettingsStore.soundRoundTrip", { SettingsStoreTests() }) { $0.testSoundNameRoundTrips() }
runCase("SettingsStore.opaqueOnHover", { SettingsStoreTests() }) { $0.testOpaqueOnHoverRoundTrips() }
runCase("SettingsStore.tolerantDecode", { SettingsStoreTests() }) { try $0.testMissingKeysFallBackToDefaultsWithoutWipingOthers() }

// MARK: - WatchStoreTests
runCase("WatchStore.roundTrip", { WatchStoreTests() }) { try $0.testRoundTrip() }
runCase("WatchStore.missingFile", { WatchStoreTests() }) { $0.testMissingFileLoadsEmpty() }
runCase("WatchStore.corruptFile", { WatchStoreTests() }) { try $0.testCorruptFileIsTolerated() }

// MARK: - Report
print("")
if TestReporter.failures.isEmpty {
    print("✓ all tests passed — \(TestReporter.checks) checks")
    exit(0)
} else {
    print("✗ \(TestReporter.failures.count) failure(s) of \(TestReporter.checks) checks:\n")
    for failure in TestReporter.failures { print("  • \(failure)") }
    exit(1)
}
