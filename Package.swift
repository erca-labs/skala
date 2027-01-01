// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Skala",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Skala", targets: ["Skala"])
    ],
    targets: [
        .executableTarget(
            name: "Skala",
            path: "Sources/Skala",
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
        ),
        .testTarget(
            name: "SkalaTests",
            dependencies: ["Skala"],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
