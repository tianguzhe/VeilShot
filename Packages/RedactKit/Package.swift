// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RedactKit", platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "RedactKit", targets: ["RedactCore", "RedactVision", "RedactRender"])],
    targets: [
        .target(name: "RedactCore"),
        .target(name: "RedactVision", dependencies: ["RedactCore", "RedactRender"]),
        .target(name: "RedactRender", dependencies: ["RedactCore"]),
        .executableTarget(name: "VeilCheck", dependencies: ["RedactCore", "RedactVision", "RedactRender"]),
        .testTarget(name: "RedactKitTests", dependencies: ["RedactCore", "RedactVision", "RedactRender"]),
    ]
)
