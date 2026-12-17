// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Nacre",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NacreDomain", path: "macOS/Domain"),
        .target(name: "NacreApplication", dependencies: ["NacreDomain"], path: "macOS/Application"),
        .target(
            name: "NacreInfrastructure",
            dependencies: ["NacreDomain", "NacreApplication"],
            path: "macOS/Infrastructure"
        ),
        .target(
            name: "NacrePresentation",
            dependencies: ["NacreDomain", "NacreApplication"],
            path: "macOS/Presentation"
        ),
        .executableTarget(
            name: "Nacre",
            dependencies: ["NacreDomain", "NacreApplication", "NacreInfrastructure", "NacrePresentation"],
            path: "macOS/App"
        ),
        .testTarget(
            name: "NacreTests",
            dependencies: ["NacreDomain", "NacreInfrastructure", "NacrePresentation"],
            path: "Tests"
        )
    ]
)
