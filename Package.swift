// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Nacre",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Nacre", path: "macOS", exclude: ["Info.plist", "Resources"])]
)
