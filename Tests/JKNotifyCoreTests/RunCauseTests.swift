import Foundation

/// "Ran by me" hinges on reading the triggering user from two different `jk` shapes.
final class RunCauseTests: XCTestCase {

    func testRunViewCauseUserId() {
        XCTAssertEqual(Fixtures.run(Fixtures.runViewWithCause).triggeredByUserId, "danny.p")
    }

    func testRunListSelectCausesUserId() {
        let list = try! JSONDecoder().decode(RunList.self, from: Data(Fixtures.runListWithCauses.utf8))
        XCTAssertEqual(list.items.first?.triggeredByUserId, "danny.p")
    }

    func testTimerCauseHasNoUser() {
        let list = try! JSONDecoder().decode(RunList.self, from: Data(Fixtures.runListTimerCause.utf8))
        XCTAssertNil(list.items.first?.triggeredByUserId, "a timer-triggered run isn't 'ran by me'")
    }

    func testRunWithoutCausesIsNil() {
        XCTAssertNil(Fixtures.run(Fixtures.runFailure).triggeredByUserId)
    }
}
