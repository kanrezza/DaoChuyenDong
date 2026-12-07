// swift-tools-version:5.10
// NotchFlow: Dynamic Island cho MacBook có notch.
// Build bằng Swift Package Manager nên chỉ cần Command Line Tools, không cần cài Xcode.
import PackageDescription

let package = Package(
    name: "NotchFlow",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "NotchFlow",
            path: "Sources/NotchFlow"
        )
    ]
)
