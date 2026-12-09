import Darwin

/// Tìm hàm (kể cả hàm riêng của macOS) lúc chạy thay vì liên kết cứng lúc build.
/// Bản macOS nào không còn hàm đó thì trả nil, tính năng tương ứng tự tắt, app không lỗi.
enum DynamicSymbol {
    static func load<T>(_ names: [String], libraries: [String] = []) -> T? {
        var handles: [UnsafeMutableRawPointer?] = [UnsafeMutableRawPointer(bitPattern: -2)] // RTLD_DEFAULT
        for path in libraries {
            handles.append(dlopen(path, RTLD_LAZY))
        }
        for name in names {
            for handle in handles {
                if let handle, let pointer = dlsym(handle, name) {
                    return unsafeBitCast(pointer, to: T.self)
                }
            }
        }
        return nil
    }
}
