// swift-tools-version:5.9
//
// The app is built from Stengttunnel.xcodeproj. This package only exists so
// the platform-independent logic in StengtTunnel/Core can be unit tested
// with `swift test`, also on Linux.

import PackageDescription

let package = Package(
    name: "StengtTunnelCore",
    targets: [
        .target(name: "StengtTunnelCore", path: "StengtTunnel/Core"),
        .testTarget(name: "CoreTests", dependencies: ["StengtTunnelCore"], path: "Tests/CoreTests"),
    ]
)
