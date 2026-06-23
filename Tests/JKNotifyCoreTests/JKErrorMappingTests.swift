import Foundation

final class JKErrorMappingTests: XCTestCase {

    func testExitCodesMapToTypedErrors() {
        XCTAssertEqual(JKError(exitCode: 1), .general)
        XCTAssertEqual(JKError(exitCode: 2), .validation)
        XCTAssertEqual(JKError(exitCode: 3), .notFound)
        XCTAssertEqual(JKError(exitCode: 4), .auth)
        XCTAssertEqual(JKError(exitCode: 5), .permission)
        XCTAssertEqual(JKError(exitCode: 6), .connectivity)
        XCTAssertEqual(JKError(exitCode: 7), .timeout)
        XCTAssertEqual(JKError(exitCode: 8), .unsupported)
    }

    func testUnmappedExitCodeIsOther() {
        XCTAssertEqual(JKError(exitCode: 99), .other(99))
    }

    func testAuthErrorMessageDirectsToLogin() {
        XCTAssertTrue(JKError.auth.userMessage.contains("jk auth login"))
    }

    func testConnectivityMessageIsPlain() {
        XCTAssertEqual(JKError.connectivity.userMessage, "Can't reach Jenkins")
    }
}
