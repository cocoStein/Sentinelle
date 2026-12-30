// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Sentinelle",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SentinelleCore", targets: ["SentinelleCore"]),
        .executable(name: "Sentinelle", targets: ["Sentinelle"])
    ],
    targets: [
        .target(
            name: "SentinelleCore",
            path: "Sources/SentinelleCore"
        ),
        .executableTarget(
            name: "Sentinelle",
            dependencies: ["SentinelleCore"],
            path: "Sources/Sentinelle",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "SentinelleCoreTests",
            dependencies: ["SentinelleCore"],
            path: "Tests/SentinelleCoreTests"
        )
    ]
)
