// swift-tools-version:5.10
// NotchFlow: Dynamic Island cho MacBook có notch.
// Build bằng Swift Package Manager nên chỉ cần Command Line Tools, không cần cài Xcode.
import PackageDescription

let package = Package(
    name: "NotchFlow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotchFlow", targets: ["NotchFlow"]),
        // Trợ giúp "Đang phát": app KHÔNG liên kết thư viện này, mà /usr/bin/perl nạp nó lúc chạy
        // (xem Sources/NotchFlowMedia/include/NotchFlowMedia.h). bundle.sh chép vào Contents/Frameworks.
        .library(name: "NotchFlowMedia", type: .dynamic, targets: ["NotchFlowMedia"]),
    ],
    targets: [
        .executableTarget(
            name: "NotchFlow",
            path: "Sources/NotchFlow"
        ),
        .target(
            name: "NotchFlowMedia",
            path: "Sources/NotchFlowMedia",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [.linkedFramework("Foundation")]
        ),
    ]
)
