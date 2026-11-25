// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ImmijCore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "ImmijCore", targets: ["ImmijCore"])],
    targets: [
        .target(name: "ImmijCore"),
        .testTarget(name: "ImmijCoreTests", dependencies: ["ImmijCore"]),
    ],
    swiftLanguageModes: [.v6]
)
