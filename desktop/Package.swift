// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "DaisyDesktop",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "DaisyDesktop", targets: ["DaisyMenuBar"]),
    ],
    targets: [
        .executableTarget(
            name: "DaisyMenuBar",
            path: "macos"
        ),
        .testTarget(
            name: "DaisyMenuBarTests",
            dependencies: ["DaisyMenuBar"],
            path: "tests/DaisyMenuBarTests"
        ),
    ]
)
