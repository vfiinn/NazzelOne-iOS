// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NazzelOne",
    defaultLocalization: "ar",
    platforms: [
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "NazzelOne",
            targets: ["NazzelOne"]
        ),
    ],
    targets: [
        .target(
            name: "NazzelOne",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
    ]
)
