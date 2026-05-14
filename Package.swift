// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DiskSpaceAnalyzer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DiskSpaceAnalyzer", targets: ["DiskSpaceAnalyzer"])
    ],
    targets: [
        .executableTarget(
            name: "DiskSpaceAnalyzer",
            path: "Sources/DiskSpaceAnalyzer"
        )
    ]
)
