// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "hbar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HbarCore"),
        .executableTarget(name: "hbar", dependencies: ["HbarCore"]),
        // not "Hbar": the default APFS volume is case-insensitive, it would collide with the CLI
        .executableTarget(name: "HbarApp", dependencies: ["HbarCore"], exclude: ["AppIcon.icns"], resources: [.copy("MenuBarIcon.pdf")]),
        .testTarget(name: "HbarCoreTests", dependencies: ["HbarCore"]),
    ]
)
