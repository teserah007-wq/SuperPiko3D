// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SuperPiko3D",
    platforms: [
        .iOS(.v15),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "SuperPiko3D",
            targets: ["SuperPiko3D"]
        ),
    ],
    targets: [
        .target(
            name: "SuperPiko3D"
        ),
    ]
)
