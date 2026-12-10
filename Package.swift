// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SupremeDisplay",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SupremeDisplay", targets: ["SupremeDisplay"]),
    ],
    targets: [
        // Declarations for the private macOS display APIs (IOAVService DDC,
        // CGVirtualDisplay, SkyLight HDR) plus tiny C/ObjC helpers around them.
        .target(
            name: "CDisplayPrivate",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Foundation"),
            ]
        ),
        .executableTarget(
            name: "SupremeDisplay",
            dependencies: ["CDisplayPrivate"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "SupremeDisplayTests",
            dependencies: ["SupremeDisplay"]
        ),
    ]
)
