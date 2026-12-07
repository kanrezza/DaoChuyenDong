import Foundation

/// Báo khi một file mới xuất hiện xong xuôi trong một thư mục: dùng cho Tải về (tải xong file)
/// và thư mục lưu ảnh chụp màn hình.
/// Theo dõi bằng sự kiện của hệ thống tệp trên chính thư mục (chỉ thức dậy khi có file thêm/đổi tên),
/// không quét định kỳ, không đọc nội dung file.
///
/// Trình duyệt và macOS ghi vào file tạm (.crdownload, .download, .part, file ẩn ".Screenshot…") rồi đổi tên
/// khi xong, nên "tên mới xuất hiện, không phải file tạm" nghĩa là đã xong. File còn đang được ghi thì hẹn xem lại.
@MainActor
final class NewFileWatcher {
    /// (file mới nhất, số file khác xong cùng lúc)
    var onFinished: ((URL, Int) -> Void)?

    private let folderProvider: () -> URL
    private let accept: (URL) -> Bool
    private var folder: URL?
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var scanTask: Task<Void, Never>?

    private static let partialSuffixes = [".crdownload", ".download", ".part", ".partial", ".tmp", ".opdownload"]

    /// `folder` được đọc lại mỗi lần bật (vd người dùng đổi nơi lưu ảnh chụp màn hình).
    init(folder: @escaping () -> URL, accept: @escaping (URL) -> Bool = { _ in true }) {
        self.folderProvider = folder
        self.accept = accept
    }

    /// Thư mục Tải về: mọi file trừ file đang tải dở.
    static func downloads() -> NewFileWatcher {
        NewFileWatcher(folder: {
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        })
    }

    /// Nơi macOS lưu ảnh chụp màn hình (mặc định Màn hình nền): chỉ ảnh chụp và bản ghi màn hình.
    static func screenshots() -> NewFileWatcher {
        NewFileWatcher(folder: { ScreenCaptureFiles.folder() }, accept: { ScreenCaptureFiles.isCapture($0) })
    }

    func start() {
        guard source == nil else { return }
        let folder = folderProvider()
        self.folder = folder
        // File có sẵn lúc bật thì không báo.
        known = Set(currentNames(in: folder) ?? [])
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            NSLog("NotchFlow: không theo dõi được %@ (chưa cấp quyền?)", folder.path)
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write, .rename, .delete],
                                                               queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.scheduleScan(after: 0.8)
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
        folder = nil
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
        guard source != nil, let folder, let names = currentNames(in: folder) else { return }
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
            if accept(url) {
                finished.append((url: url, date: modified))
            }
        }
        if stillWriting {
            scheduleScan(after: 1.2)
        }
        guard let latest = finished.max(by: { $0.date < $1.date }) else { return }
        onFinished?(latest.url, finished.count - 1)
    }

    private func currentNames(in folder: URL) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    }

    /// File ẩn (.DS_Store, file tạm) hoặc file đang tải dở.
    private static func isPartial(_ name: String) -> Bool {
        if name.hasPrefix(".") { return true }
        let lower = name.lowercased()
        return partialSuffixes.contains { lower.hasSuffix($0) }
    }
}
