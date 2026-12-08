// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QuickSlots",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "QuickSlots", targets: ["QuickSlots"]),
    ],
    targets: [
        .executableTarget(
            name: "QuickSlots",
            path: "QuickSlots",
            exclude: [
                "Resources",
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "QuickSlotsTests",
            dependencies: ["QuickSlots"],
            path: "QuickSlotsTests"
        ),
    ]
)
