// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "OpenTermHere",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "OpenTermHere", targets: ["OpenTermHere"])
    ],
    targets: [
        .executableTarget(
            name: "OpenTermHere"
        ),
        .testTarget(
            name: "OpenTermHereTests",
            dependencies: ["OpenTermHere"]
        )
    ]
)
