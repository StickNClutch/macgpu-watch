// swift-tools-version: 5.8
import PackageDescription

let package = Package(
    name: "MacGPUWatch",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "MacGPUWatch", targets: ["MacGPUWatch"]),
        .executable(name: "MacGPUWatchApp", targets: ["MacGPUWatchApp"]),
        .library(name: "GPUMonitorKit", targets: ["GPUMonitorKit"]),
    ],
    targets: [
        // Shared data collection library
        .target(
            name: "GPUMonitorKit",
            path: "Sources/GPUMonitorKit",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        // CLI tool
        .executableTarget(
            name: "MacGPUWatch",
            dependencies: ["GPUMonitorKit"],
            path: "Sources/MacGPUWatch",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        // SwiftUI GUI app
        .executableTarget(
            name: "MacGPUWatchApp",
            dependencies: ["GPUMonitorKit"],
            path: "Sources/MacGPUWatchApp",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
    ]
)
