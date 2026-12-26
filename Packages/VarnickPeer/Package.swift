// swift-tools-version:6.2
import PackageDescription

// What a Varnick host's relay needs and nothing else: Foundation and POSIX, with no MLX, SwiftTerm or
// AppKit, so a Linux host builds it alone (ADR 0007, sessions-hosted-only-on-macs). The Mac app links the
// library by path; `varnick-peer` is the headless host's binary, built here with `--package-path`.
let package = Package(
    name: "VarnickPeer",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "VarnickPeer", targets: ["VarnickPeer"]),
        .executable(name: "varnick-peer", targets: ["varnick-peer"]),
        .executable(name: "message-check", targets: ["message-check"]),
        .executable(name: "secret-check", targets: ["secret-check"]),
        .executable(name: "update-check", targets: ["update-check"]),
        .executable(name: "tree-check", targets: ["tree-check"]),
        .executable(name: "saved-check", targets: ["saved-check"]),
        .executable(name: "update-tool", targets: ["update-tool"]),
    ],
    targets: [
        .target(name: "VarnickPeer", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "varnick-peer", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "message-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "secret-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "update-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "tree-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "saved-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "update-tool", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
