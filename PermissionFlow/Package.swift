// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PermissionFlow",
    platforms: [.macOS(.v14)],
    products: [.library(name: "PermissionFlow", targets: ["PermissionFlow"])],
    targets: [
        .target(name: "PermissionFlow"),
        .testTarget(name: "PermissionFlowTests", dependencies: ["PermissionFlow"])
    ]
)
