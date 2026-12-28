// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "TwinPad",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TwinPadCore",
            targets: ["TwinPadCore"]
        ),
        .executable(
            name: "TwinPad",
            targets: ["TwinPad"]
        )
    ],
    targets: [
        .target(
            name: "TwinPadCore",
            path: "Sources/TwinPadCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Network"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "TwinPad",
            dependencies: ["TwinPadCore"],
            path: "Sources/TwinPad"
        ),
        .testTarget(
            name: "TwinPadCoreTests",
            dependencies: ["TwinPadCore"],
            path: "Tests/TwinPadCoreTests"
        )
    ]
)
