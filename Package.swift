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
        // CGS modes, display enable, SkyLight HDR, DisplayServices) plus tiny C/ObjC helpers around them.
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
                .linkedFramework("Carbon"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "SupremeDisplayTests",
            dependencies: ["SupremeDisplay"]
        ),
    ]
)
