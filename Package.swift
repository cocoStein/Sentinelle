// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacMotionGuard",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "MacMotionGuardCore", targets: ["MacMotionGuardCore"]),
        .executable(name: "MacMotionGuard", targets: ["MacMotionGuard"])
    ],
    targets: [
        .target(
            name: "MacMotionGuardCore",
            path: "Sources/MacMotionGuardCore"
        ),
        .executableTarget(
            name: "MacMotionGuard",
            dependencies: ["MacMotionGuardCore"],
            path: "Sources/MacMotionGuard",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "MacMotionGuardCoreTests",
            dependencies: ["MacMotionGuardCore"],
            path: "Tests/MacMotionGuardCoreTests"
        )
    ]
)
