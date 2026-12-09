import Foundation

/// App trước đây tên NotchFlow (mã app local.notchflow.app). Với macOS, app đổi mã là một app khác hẳn,
/// nên lần đầu chạy bản Đảo Chuyển Động thì chép những gì bạn đã chỉnh từ bản cũ sang:
/// - Cài đặt (UserDefaults của local.notchflow.app);
/// - kệ file (~/Library/Application Support/NotchFlow → DaoChuyenDong).
/// Không chép cờ "đã hỏi quyền Ghi màn hình" và "đã bật mở cùng macOS": quyền và mục đăng nhập gắn với mã app,
/// app mới phải xin và đăng ký lại. Chạy một lần, trước khi phần nào khác đọc Cài đặt.
enum RenameMigration {
    private static let oldDomain = "local.notchflow.app"
    private static let doneKey = "migratedFromNotchFlow"
    private static let notCopied: Set<String> = ["askedScreenRecording", "launchAtLoginConfigured"]

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)

        if let old = defaults.persistentDomain(forName: oldDomain) {
            var copied = 0
            for (key, value) in old where !notCopied.contains(key) && !key.hasPrefix("NS") {
                guard defaults.object(forKey: key) == nil else { continue }
                defaults.set(value, forKey: key)
                copied += 1
            }
            NSLog("Đổi tên: đã chép %ld mục Cài đặt từ bản NotchFlow cũ", copied)
        }

        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let oldFolder = support.appendingPathComponent("NotchFlow", isDirectory: true)
        let newFolder = support.appendingPathComponent("DaoChuyenDong", isDirectory: true)
        if files.fileExists(atPath: oldFolder.path), !files.fileExists(atPath: newFolder.path) {
            do {
                try files.moveItem(at: oldFolder, to: newFolder)
                NSLog("Đổi tên: đã chuyển kệ file sang %@", newFolder.path)
            } catch {
                NSLog("Đổi tên: không chuyển được kệ file: %@", error.localizedDescription)
            }
        }
    }
}
