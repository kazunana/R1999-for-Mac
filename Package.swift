// swift-tools-version: 6.0

import Foundation
import PackageDescription

// CommandLineTools Swift 6.4 ships Testing.framework + libTestingMacros.dylib,
// but swiftbuild's explicit-module driver omits loading the TestingMacros plugin
// unless explicitly passed on CLT-only hosts.
let cltTestingMacroPlugin = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let testSwiftSettings: [SwiftSetting] = FileManager.default.fileExists(atPath: cltTestingMacroPlugin)
    ? [.unsafeFlags(["-load-plugin-library", cltTestingMacroPlugin])]
    : []

let package = Package(
    name: "R1999Mac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "R1999Core",
            targets: ["R1999Core"]
        ),
        .executable(
            name: "r1999-cli",
            targets: ["r1999-cli"]
        ),
        .executable(
            name: "R1999App",
            targets: ["R1999App"]
        )
    ],
    targets: [
        .target(
            name: "R1999Core",
            path: "Sources/R1999Core"
        ),
        .executableTarget(
            name: "r1999-cli",
            dependencies: ["R1999Core"],
            path: "Sources/r1999-cli"
        ),
        .executableTarget(
            name: "R1999App",
            dependencies: ["R1999Core"],
            path: "Sources/R1999App"
        ),
        .testTarget(
            name: "R1999CoreTests",
            dependencies: ["R1999Core"],
            path: "Tests/R1999CoreTests",
            swiftSettings: testSwiftSettings
        )
    ]
)
