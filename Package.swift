// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "OSSDesk",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "OSSCore", targets: ["OSSCore"]),
        .executable(name: "oss-cli", targets: ["OSSCLI"]),
        .executable(name: "OSSDesk", targets: ["OSSDesk"])
    ],
    targets: [
        .target(name: "OSSCore"),
        .executableTarget(name: "OSSCLI", dependencies: ["OSSCore"]),
        .executableTarget(name: "OSSDesk", dependencies: ["OSSCore"]),
        .testTarget(name: "OSSCoreTests", dependencies: ["OSSCore"])
    ]
)
