// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "BeitragPlayer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "BeitragPlayer",
            targets: ["BeitragPlayer"]
        )
    ],
    targets: [
        .executableTarget(
            name: "BeitragPlayer",
            path: "Sources/BeitragPlayer",
            resources: [
                .process("Rendering/Shaders.metal")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("MediaPlayer"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("VideoToolbox")
            ]
        )
    ]
)
