// swift-tools-version: 6.0
import Foundation
import PackageDescription

// With only the Command Line Tools installed, SwiftPM's explicit-module build sometimes
// leaves the swift-testing macro plugin out of the test compile. Load it explicitly, but
// only when they're the active toolchain: Xcode's compiler can't load their plugin.
let cltTestingMacros = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let developerDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"]
    ?? (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")) ?? ""
let testSwiftSettings: [SwiftSetting] = developerDir.hasPrefix("/Library/Developer/CommandLineTools")
    && FileManager.default.fileExists(atPath: cltTestingMacros)
    ? [.unsafeFlags(["-load-plugin-library", cltTestingMacros])]
    : []

let package = Package(
    name: "ReFocus",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ReFocusKit", targets: ["ReFocusKit"]),
        .executable(name: "refocus", targets: ["refocus"]),
        .executable(name: "ReFocusApp", targets: ["ReFocusApp"]),
    ],
    targets: [
        .target(
            name: "ReFocusKit",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(name: "refocus", dependencies: ["ReFocusKit"]),
        .executableTarget(name: "ReFocusApp", dependencies: ["ReFocusKit"]),
        .testTarget(name: "ReFocusKitTests", dependencies: ["ReFocusKit"],
                    swiftSettings: testSwiftSettings),
    ]
)
