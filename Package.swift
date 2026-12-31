// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GridDraw",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "GridDrawCore", targets: ["GridDrawCore"]),
        .executable(name: "GridDraw", targets: ["GridDraw"])
    ],
    targets: [
        .target(
            name: "GridDrawCore",
            path: "Sources/GridDrawCore"
        ),
        .executableTarget(
            name: "GridDraw",
            dependencies: ["GridDrawCore"],
            path: "Sources/GridDraw",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .testTarget(
            name: "GridDrawCoreTests",
            dependencies: ["GridDrawCore"],
            path: "Tests/GridDrawCoreTests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
