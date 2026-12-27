// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FirnCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "FirnCore", targets: ["FirnCore"])],
    targets: [
        .target(name: "FirnCore"),
        .executableTarget(name: "firn-eval", dependencies: ["FirnCore"]),
        .testTarget(name: "FirnCoreTests", dependencies: ["FirnCore"]),
    ]
)
