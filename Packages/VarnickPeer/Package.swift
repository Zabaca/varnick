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
        .executable(name: "slot-check", targets: ["slot-check"]),
        .executable(name: "runs-check", targets: ["runs-check"]),
        .executable(name: "voice-check", targets: ["voice-check"]),
        .executable(name: "open-check", targets: ["open-check"]),
        .executable(name: "message-check", targets: ["message-check"]),
        .executable(name: "watch-check", targets: ["watch-check"]),
        .executable(name: "cookie-check", targets: ["cookie-check"]),
        .executable(name: "load-check", targets: ["load-check"]),
        .executable(name: "engine-check", targets: ["engine-check"]),
        .executable(name: "first-run-check", targets: ["first-run-check"]),
        .executable(name: "windows-check", targets: ["windows-check"]),
        .executable(name: "move-check", targets: ["move-check"]),
        .executable(name: "title-check", targets: ["title-check"]),
        .executable(name: "transcripts-check", targets: ["transcripts-check"]),
        .executable(name: "update-check", targets: ["update-check"]),
        .executable(name: "tree-check", targets: ["tree-check"]),
        .executable(name: "saved-check", targets: ["saved-check"]),
        .executable(name: "log-check", targets: ["log-check"]),
        .executable(name: "pane-check", targets: ["pane-check"]),
        .executable(name: "update-tool", targets: ["update-tool"]),
    ],
    targets: [
        .target(name: "VarnickPeer", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "varnick-peer", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "slot-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "runs-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "voice-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "open-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "message-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "watch-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "cookie-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "load-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "engine-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "first-run-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "windows-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "move-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "title-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "transcripts-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "update-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "tree-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "saved-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "log-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "pane-check", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "update-tool", dependencies: ["VarnickPeer"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
