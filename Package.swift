// swift-tools-version: 6.0
import Foundation
import PackageDescription

// With only the Command Line Tools installed, SwiftPM's explicit-module build sometimes
// leaves the swift-testing macro plugin out of the test compile. Load it explicitly.
let cltTestingMacros = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let testSwiftSettings: [SwiftSetting] = FileManager.default.fileExists(atPath: cltTestingMacros)
    ? [.unsafeFlags(["-load-plugin-library", cltTestingMacros])]
    : []

let package = Package(
    name: "ScarlettControl",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ScarlettKit", targets: ["ScarlettKit"]),
        .executable(name: "scarlett", targets: ["scarlett"]),
        .executable(name: "ScarlettMixer", targets: ["ScarlettMixer"]),
    ],
    targets: [
        .target(
            name: "ScarlettKit",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(name: "scarlett", dependencies: ["ScarlettKit"]),
        .executableTarget(name: "ScarlettMixer", dependencies: ["ScarlettKit"]),
        .testTarget(name: "ScarlettKitTests", dependencies: ["ScarlettKit"],
                    swiftSettings: testSwiftSettings),
    ]
)
