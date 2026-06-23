// swift-tools-version: 5.9
import PackageDescription

// NOTE: This manifest is valid, but `swift build` cannot run on this machine until
// its Command Line Tools is repaired (a stale duplicate SwiftBridging module map).
// Day-to-day building/testing goes through ./build.sh, which drives swiftc directly
// and compiles each executable as a single module — hence the `SPM_MODULE` guard on
// the app's `import JKNotifyCore` (defined only here, for the SPM path).
//
// The unit tests use a tiny built-in harness (Tests/JKNotifyCoreTests) run via
// `./build.sh test`, since the XCTest bundle runner needs Xcode. When a full
// toolchain is available, they can be promoted back to an XCTest target.
let package = Package(
    name: "jk-notify",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "JKNotifyCore", targets: ["JKNotifyCore"]),
        .executable(name: "jk-notify", targets: ["JKNotifyApp"]),
    ],
    targets: [
        .target(name: "JKNotifyCore"),
        .executableTarget(
            name: "JKNotifyApp",
            dependencies: ["JKNotifyCore"],
            swiftSettings: [.define("SPM_MODULE")]
        ),
    ]
)
