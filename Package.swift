// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScarlettControl",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ScarlettKit", targets: ["ScarlettKit"]),
        .executable(name: "scarlett", targets: ["scarlett"]),
    ],
    targets: [
        .target(
            name: "ScarlettKit",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(name: "scarlett", dependencies: ["ScarlettKit"]),
        .testTarget(name: "ScarlettKitTests", dependencies: ["ScarlettKit"]),
    ]
)
