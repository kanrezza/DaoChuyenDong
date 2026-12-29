import AppKit

/// Kệ file: giữ tạm file để kéo sang app khác.
/// CHỈ lưu đường dẫn, không sao chép, không di chuyển, không xoá file của người dùng.
/// "Bỏ khỏi kệ" chỉ bỏ đường dẫn khỏi danh sách.
@MainActor
final class FileShelf: ObservableObject {
    struct Item: Identifiable, Codable, Equatable {
        let id: UUID
        let path: String
        let size: Int64?
        let isDirectory: Bool

        var url: URL { URL(fileURLWithPath: path) }
        var name: String { url.lastPathComponent }
        var exists: Bool { FileManager.default.fileExists(atPath: path) }
        var sizeText: String {
            if isDirectory { return "Thư mục" }
            guard let size else { return "" }
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
    }

    @Published private(set) var items: [Item] = []

    static let limit = 30
    private let storeURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        storeURL = support.appendingPathComponent("DaoChuyenDong", isDirectory: true)
            .appendingPathComponent("shelf.json")
        load()
    }

    func add(_ urls: [URL]) {
        var changed = false
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL.path
            guard !items.contains(where: { $0.path == path }) else { continue }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            let item = Item(id: UUID(),
                            path: path,
                            size: values?.fileSize.map { Int64($0) },
                            isDirectory: values?.isDirectory ?? false)
            items.insert(item, at: 0)
            changed = true
        }
        guard changed else { return }
        if items.count > Self.limit {
            items.removeLast(items.count - Self.limit)
        }
        save()
    }

    func remove(_ item: Item) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func open(_ item: Item) {
        NSWorkspace.shared.open(item.url)
    }

    func reveal(_ item: Item) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    // MARK: - Lưu danh sách (ổ trong, vài KB)

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([Item].self, from: data) else { return }
        // Chỉ nhận đường dẫn tuyệt đối (file bị sửa tay hay hỏng thì bỏ dòng lạ).
        items = decoded.filter { $0.path.hasPrefix("/") }
        // File tạo từ bản cũ có thể để người khác trên máy đọc được: siết lại ngay (rw-------).
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storeURL.path)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: storeURL, options: .atomic)
            // Danh sách đường dẫn file của bạn: chỉ chủ máy đọc được (rw-------).
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storeURL.path)
        }
    }
}
