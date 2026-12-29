import Foundation

/// Đọc cảnh báo mà Spotless Mac ghi vào ~/Library/Application Support/DonMac/watch.jsonl
/// (mỗi dòng: {"t": …, "kind": …, "text": …}).
/// Theo dõi bằng sự kiện của hệ thống tệp: chỉ thức dậy khi file có dòng mới, không đọc định kỳ.
/// Chỉ báo cảnh báo mới từ lúc Đảo Chuyển Động chạy, không phát lại cảnh báo cũ.
@MainActor
final class SpotlessWatcher {
    var onEvent: ((String, String) -> Void)?

    private let directory = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/DonMac", isDirectory: true)
    private var fileURL: URL { directory.appendingPathComponent("watch.jsonl") }

    private var handle: FileHandle?
    private var fileSource: DispatchSourceFileSystemObject?
    private var directorySource: DispatchSourceFileSystemObject?
    private var offset: UInt64 = 0
    private var partial = Data()

    func start() {
        openFile(fromEnd: true)
    }

    /// Ngừng theo dõi hẳn (tắt trong Cài đặt).
    func stop() {
        closeFile()
        directorySource?.cancel()
        directorySource = nil
        partial = Data()
    }

    // MARK: - File

    private func openFile(fromEnd: Bool) {
        closeFile()
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            // Spotless chưa bật "Theo dõi nền" nên chưa có file: đợi thư mục có file mới.
            watchDirectory()
            return
        }
        self.handle = handle
        offset = fromEnd ? ((try? handle.seekToEnd()) ?? 0) : 0
        partial = Data()

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle.fileDescriptor,
                                                               eventMask: [.write, .extend, .delete, .rename],
                                                               queue: .main)
        source.setEventHandler { [weak self, weak source] in
            let flags = source?.data ?? []
            Task { @MainActor in
                self?.fileChanged(flags)
            }
        }
        source.resume()
        fileSource = source
    }

    private func closeFile() {
        fileSource?.cancel()
        fileSource = nil
        try? handle?.close()
        handle = nil
    }

    private func fileChanged(_ flags: DispatchSource.FileSystemEvent) {
        if flags.contains(.delete) || flags.contains(.rename) {
            // File bị thay (ví dụ Spotless dọn file): mở lại, đọc từ đầu file mới.
            openFile(fromEnd: false)
            return
        }
        readNewLines()
    }

    private func readNewLines() {
        guard let handle else { return }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < offset {
            // File bị cắt ngắn: bỏ qua phần cũ.
            offset = size
            partial = Data()
            return
        }
        // Chỉ đọc tối đa 256 KB mới nhất mỗi lần: file bị ghi vào hàng loạt cũng không làm app ngốn bộ nhớ.
        let maxRead: UInt64 = 256 * 1024
        if size - offset > maxRead {
            offset = size - maxRead
            partial = Data()
        }
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return }
        offset += UInt64(data.count)
        partial.append(data)
        // Một "dòng" dài bất thường (không có xuống dòng): bỏ, không giữ mãi trong bộ nhớ.
        if partial.count > 64 * 1024, partial.firstIndex(of: 0x0A) == nil {
            partial = Data()
            return
        }

        var latest: (String, String)?
        while let newline = partial.firstIndex(of: 0x0A) {
            let line = Data(partial[partial.startIndex..<newline])
            partial.removeSubrange(partial.startIndex...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let kind = object["kind"] as? String,
                  let text = object["text"] as? String else { continue }
            latest = (String(kind.prefix(32)), Self.displayText(text))
        }
        // Nhiều cảnh báo cùng lúc thì chỉ báo cái mới nhất.
        if let latest {
            onEvent?(latest.0, latest.1)
        }
    }

    /// Chữ hiện trên notch: bỏ ký tự điều khiển, gộp xuống dòng, tối đa 160 ký tự.
    static func displayText(_ text: String) -> String {
        let cleaned = String(text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) })
            .trimmingCharacters(in: .whitespaces)
        return cleaned.count > 160 ? String(cleaned.prefix(159)) + "…" : cleaned
    }

    // MARK: - Thư mục (khi chưa có file)

    private func watchDirectory() {
        guard directorySource == nil else { return }
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            NSLog("chưa thấy thư mục dữ liệu của Spotless, bỏ qua cảnh báo từ Spotless.")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write],
                                                               queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.directoryChanged()
            }
        }
        source.setCancelHandler {
            close(descriptor)
        }
        source.resume()
        directorySource = source
    }

    private func directoryChanged() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        directorySource?.cancel()
        directorySource = nil
        openFile(fromEnd: false)
    }
}
