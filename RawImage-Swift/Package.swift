// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RawImage",
    platforms: [.macOS(.v15)],
    targets: [
        // Decoding, export and viewport math. No UI, so it can be unit tested.
        .target(name: "RawImageCore"),
        .executableTarget(name: "RawImage", dependencies: ["RawImageCore"]),
        .testTarget(name: "RawImageCoreTests", dependencies: ["RawImageCore"]),
    ]
)
