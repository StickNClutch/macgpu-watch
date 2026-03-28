// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacGPUWatch",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "MacGPUWatch",
            path: "Sources/MacGPUWatch",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("Metal"),
                .linkedFramework("CoreGraphics"),
            ]
        )
    ]
)
