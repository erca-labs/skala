// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Takt",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Takt", targets: ["Takt"])
    ],
    targets: [
        .executableTarget(
            name: "Takt",
            path: "Sources/Takt",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SystemConfiguration")
            ]
        )
    ]
)
