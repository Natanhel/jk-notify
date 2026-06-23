import Foundation

// Minimal XCTest-compatible subset so the test files run via plain `swiftc` in
// environments without Xcode's xctest bundle runner. Only the assertions this
// suite actually uses are implemented. When SwiftPM/Xcode is healthy, swapping
// these files back to `import XCTest` requires no other changes.

enum TestReporter {
    static var checks = 0
    static var failures: [String] = []
    static func fail(_ message: String) { failures.append(message) }
}

open class XCTestCase {
    public init() {}
    open func setUpWithError() throws {}
    open func tearDownWithError() throws {}
}

func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () -> T, _ b: @autoclosure () -> T,
                                  _ message: @autoclosure () -> String = "",
                                  file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    let (x, y) = (a(), b())
    if x != y {
        TestReporter.fail("\(file):\(line) XCTAssertEqual failed: (\(x)) != (\(y)) \(message())")
    }
}

func XCTAssertEqual<T: FloatingPoint>(_ a: @autoclosure () -> T, _ b: @autoclosure () -> T,
                                      accuracy: T, _ message: @autoclosure () -> String = "",
                                      file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    let (x, y) = (a(), b())
    if abs(x - y) > accuracy {
        TestReporter.fail("\(file):\(line) XCTAssertEqual(accuracy) failed: (\(x)) != (\(y)) ± \(accuracy) \(message())")
    }
}

func XCTAssertNil(_ a: @autoclosure () -> Any?, _ message: @autoclosure () -> String = "",
                  file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    if let value = a() {
        TestReporter.fail("\(file):\(line) XCTAssertNil failed: got (\(value)) \(message())")
    }
}

func XCTAssertNotNil(_ a: @autoclosure () -> Any?, _ message: @autoclosure () -> String = "",
                     file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    if a() == nil {
        TestReporter.fail("\(file):\(line) XCTAssertNotNil failed \(message())")
    }
}

func XCTFail(_ message: String = "", file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    TestReporter.fail("\(file):\(line) XCTFail \(message)")
}

func XCTAssertTrue(_ a: @autoclosure () -> Bool, _ message: @autoclosure () -> String = "",
                   file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    if !a() { TestReporter.fail("\(file):\(line) XCTAssertTrue failed \(message())") }
}

func XCTAssertFalse(_ a: @autoclosure () -> Bool, _ message: @autoclosure () -> String = "",
                    file: StaticString = #file, line: UInt = #line) {
    TestReporter.checks += 1
    if a() { TestReporter.fail("\(file):\(line) XCTAssertFalse failed \(message())") }
}
