// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MaskData",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MaskData", targets: ["MaskData"])],
    targets: [
        .executableTarget(name: "MaskData"),
        .testTarget(name: "MaskDataTests", dependencies: ["MaskData"])
    ]
)
