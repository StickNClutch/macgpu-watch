// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "macgpu-watch",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "macgpu-watch", targets: ["MacGPUWatch"]),
        .library(name: "GPUMonitorKit", targets: ["GPUMonitorKit"]),
    ],
    targets: [
        .target(
            name: "GPUMonitorKit",
            path: "Sources/GPUMonitorKit",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
            ]
        ),
        .executableTarget(
            name: "MacGPUWatch",
            dependencies: ["GPUMonitorKit"],
            path: "Sources/MacGPUWatch",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
            ]
        ),
    ]
)
