// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "GrabGist",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "GrabGistCore", targets: ["GrabGistCore"]),
        .executable(name: "grabgist", targets: ["grabgist"]),
        .executable(name: "GrabGistApp", targets: ["GrabGistApp"]),
    ],
    targets: [
        .target(name: "GrabGistCore"),
        .executableTarget(name: "grabgist", dependencies: ["GrabGistCore"]),
        .executableTarget(name: "GrabGistApp", dependencies: ["GrabGistCore"]),
        .testTarget(name: "GrabGistCoreTests", dependencies: ["GrabGistCore"]),
    ]
)
