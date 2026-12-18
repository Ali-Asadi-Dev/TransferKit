// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TransferKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "TransferKit", targets: ["TransferKit"]),
        .executable(name: "transfer-demo", targets: ["TransferDemo"])
    ],
    targets: [
        .target(name: "TransferKit"),
        .executableTarget(name: "TransferDemo", dependencies: ["TransferKit"]),
        .testTarget(name: "TransferKitTests", dependencies: ["TransferKit"])
    ]
)
