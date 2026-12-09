// swift-tools-version:5.10
// Đảo Chuyển Động (DaoChuyenDong): Dynamic Island cho MacBook có notch.
// Build bằng Swift Package Manager nên chỉ cần Command Line Tools, không cần cài Xcode.
import PackageDescription

let package = Package(
    name: "DaoChuyenDong",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DaoChuyenDong", targets: ["DaoChuyenDong"]),
        // Trợ giúp "Đang phát": app KHÔNG liên kết thư viện này, mà /usr/bin/perl nạp nó lúc chạy
        // (xem Sources/DaoChuyenDongMedia/include/DaoChuyenDongMedia.h). bundle.sh chép vào Contents/Frameworks.
        .library(name: "DaoChuyenDongMedia", type: .dynamic, targets: ["DaoChuyenDongMedia"]),
    ],
    targets: [
        .executableTarget(
            name: "DaoChuyenDong",
            path: "Sources/DaoChuyenDong"
        ),
        .target(
            name: "DaoChuyenDongMedia",
            path: "Sources/DaoChuyenDongMedia",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [.linkedFramework("Foundation")]
        ),
    ]
)
