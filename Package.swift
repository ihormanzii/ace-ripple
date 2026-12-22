// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AceRipple",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "AceRippleCore", path: "Sources", exclude: ["AceRipple.swift", "RippleMark.swift", "Views"]),
        .testTarget(
            name: "AceRippleTests", dependencies: ["AceRippleCore"], path: "Tests",
            exclude: ["RelayHarness.swift", "test-relay.py"]),
    ]
)
