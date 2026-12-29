// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Eslaide",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "MTBridge",
            path: "Sources/MTBridge",
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .executableTarget(
            name: "Eslaide",
            dependencies: ["MTBridge"],
            path: "Sources/Eslaide",
            swiftSettings: [.define("ESLAIDE_DEV", .when(configuration: .debug))],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "EslaideTests",
            dependencies: ["Eslaide"],
            path: "Tests/EslaideTests"
        ),
    ]
)
