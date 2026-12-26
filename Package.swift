// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CodeIsland",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "CodeIslandCore", targets: ["CodeIslandCore"]),
        .executable(name: "CodeIsland", targets: ["CodeIsland"]),
        .executable(name: "CodeIslandChecks", targets: ["CodeIslandChecks"])
    ],
    targets: [
        .target(
            name: "CodeIslandCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "CodeIsland",
            dependencies: ["CodeIslandCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "CodeIslandChecks",
            dependencies: ["CodeIslandCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "CodeIslandCoreTests",
            dependencies: ["CodeIslandCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
