// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BoseCore",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "CBmapCore",
            targets: ["CBmapCore"]
        ),
        .library(
            name: "BoseCore",
            targets: ["BoseCore"]
        ),
    ],
    targets: [
        .target(
            name: "CBmapCore",
            dependencies: [],
            path: "Sources/CBmapCore",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("include"),
                .unsafeFlags(["-std=c17", "-Wall", "-Wextra", "-Wpedantic"])
            ]
        ),
        .target(
            name: "BoseCore",
            dependencies: ["CBmapCore"],
            path: "Sources/BoseCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "BoseCoreTests",
            dependencies: ["BoseCore", "CBmapCore"],
            path: "Tests/BoseCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
    ],
    swiftLanguageModes: [.v6],
    cLanguageStandard: .c17
)
