// swift-tools-version: 6.4
import PackageDescription

// The portable pattern generator can be tested without an iPhone or a simulator.
// Open HDDHaptic.xcodeproj to build the actual SwiftUI iOS app.
let package = Package(
    name: "HDDHapticCore",
    platforms: [.macOS(.v14), .iOS(.v26)],
    products: [.library(name: "HDDHapticCore", targets: ["HDDHapticCore"])],
    targets: [
        .target(name: "HDDHapticCore", path: "HDDHaptic/Core"),
        .testTarget(name: "HDDHapticCoreTests", dependencies: ["HDDHapticCore"], path: "Tests/HDDHapticCoreTests")
    ]
)
