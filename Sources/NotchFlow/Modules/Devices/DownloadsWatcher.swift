import Foundation

/// Báo khi một file trong ~/Downloads vừa tải xong.
/// Theo dõi bằng sự kiện của hệ thống tệp trên chính thư mục (chỉ thức dậy khi có file thêm/đổi tên),
/// không quét định kỳ, không đọc nội dung file.
///
/// Trình duyệt tải vào file tạm (.crdownload, .download, .part…) rồi đổi tên khi xong, nên "tên mới
/// xuất hiện, không phải file tạm" nghĩa là vừa tải xong. File còn đang được ghi thì hẹn xem lại sau.
@MainActor
final class DownloadsWatcher {
    /// (file mới nhất, số file khác xong cùng lúc)
    var onFinished: ((URL, Int) -> Void)?

    private let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Downloads", isDirectory: true)
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var scanTask: Task<Void, Never>?

    private static let partialSuffixes = [".crdownload", ".download", ".part", ".partial", ".tmp", ".opdownload"]

    func start() {
        guard source == nil else { return }
        // File có sẵn lúc bật thì không báo.
        known = Set(currentNames() ?? [])
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            NSLog("NotchFlow: không theo dõi được thư mục Tải về (chưa cấp quyền?)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write, .rename, .delete],
                                                               queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.folderChanged()
            }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        source.resume()
        self.source = source
    }

    func stop() {
        scanTask?.cancel()
        scanTask = nil
        source?.cancel()
        source = nil
    }

    private func folderChanged() {
        scheduleScan(after: 0.8)
    }

    /// Gom nhiều sự kiện liền nhau thành một lần quét.
    private func scheduleScan(after seconds: Double) {
        scanTask?.cancel()
        scanTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.scan()
        }
    }

    private func scan() {
        guard source != nil, let names = currentNames() else { return }
        let current = Set(names)
        // File bị xoá/đổi tên đi thì quên luôn.
        known.formIntersection(current)

        var finished: [(url: URL, date: Date)] = []
        var stillWriting = false
        for name in current.subtracting(known) where !Self.isPartial(name) {
            let url = folder.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]) else {
                continue
            }
            let modified = values.contentModificationDate ?? .distantPast
            if values.isDirectory != true, Date().timeIntervalSince(modified) < 1 {
                // Vừa mới ghi: có thể chưa xong, chưa đánh dấu là đã biết, xem lại sau.
                stillWriting = true
                continue
            }
            known.insert(name)
            finished.append((url: url, date: modified))
        }
        if stillWriting {
            scheduleScan(after: 1.2)
        }
        guard let latest = finished.max(by: { $0.date < $1.date }) else { return }
        onFinished?(latest.url, finished.count - 1)
    }

    private func currentNames() -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    }

    /// File ẩn (.DS_Store, file tạm của trình duyệt) hoặc file đang tải dở.
    private static func isPartial(_ name: String) -> Bool {
        if name.hasPrefix(".") { return true }
        let lower = name.lowercased()
        return partialSuffixes.contains { lower.hasSuffix($0) }
    }
}
