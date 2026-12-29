// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PermissionFlow",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PermissionFlow", targets: ["PermissionFlow"]),
        .library(name: "PermissionFlowC", type: .static, targets: ["PermissionFlowC"])
    ],
    targets: [
        .target(name: "PermissionFlow"),
        .target(name: "PermissionFlowC", dependencies: ["PermissionFlow"]),
        .target(name: "PermissionFlowHeader"),
        .testTarget(name: "PermissionFlowTests", dependencies: ["PermissionFlow", "PermissionFlowC", "PermissionFlowHeader"])
    ]
)
