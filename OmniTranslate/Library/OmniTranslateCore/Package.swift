// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "OmniTranslateCore",
    platforms: [.iOS(.v15)],
    products: [
        .library(
            name: "OmniTranslateCore",
            targets: ["OmniTranslateCore"]
        ),
    ],
    targets: [
        .target(name: "OmniTranslateCore"),
    ]
)
