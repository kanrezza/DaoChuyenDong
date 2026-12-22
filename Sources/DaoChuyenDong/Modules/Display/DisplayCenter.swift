import AppKit
import CoreGraphics

// MARK: - Danh sách màn hình

enum DisplayList {
    static func active() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func name(for id: CGDirectDisplayID) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let screen = NSScreen.screens.first { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id }
        return screen?.localizedName ?? "Màn ngoài"
    }
}

// MARK: - Độ sáng màn tích hợp

/// Độ sáng màn MacBook qua DisplayServices (hàm riêng của macOS, tìm lúc chạy).
enum BuiltInBrightness {
    private typealias GetFunction = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFunction = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
    private static let getFunction: GetFunction? = DynamicSymbol.load(["DisplayServicesGetBrightness"], libraries: [path])
    private static let setFunction: SetFunction? = DynamicSymbol.load(["DisplayServicesSetBrightness"], libraries: [path])

    static var displayID: CGDirectDisplayID? {
        DisplayList.active().first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func get() -> Float? {
        guard let getFunction, let id = displayID else { return nil }
        var value: Float = 0
        return getFunction(id, &value) == 0 ? value : nil
    }

    static func set(_ value: Float) {
        guard let setFunction, let id = displayID else { return }
        _ = setFunction(id, min(max(value, 0), 1))
    }
}

// MARK: - Độ phân giải và tần số quét (API công khai)

struct ResolutionChoice: Identifiable, Equatable {
    let width: Int
    let height: Int
    let hiDPI: Bool

    var id: String { "\(width)x\(height)\(hiDPI ? "h" : "")" }
    var label: String { "\(width) × \(height)" + (hiDPI ? " · HiDPI" : "") }
}

struct ModeInfo: Equatable {
    var choices: [ResolutionChoice]
    var current: ResolutionChoice?
    var rates: [Double]
    var currentRate: Double
}

enum DisplayModes {
    static func all(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let list = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? []
        return list.filter { $0.isUsableForDesktopGUI() }
    }

    static func resolution(of mode: CGDisplayMode) -> ResolutionChoice {
        ResolutionChoice(width: mode.width, height: mode.height, hiDPI: mode.pixelWidth > mode.width)
    }

    static func info(for id: CGDirectDisplayID) -> ModeInfo {
        let modes = all(id)
        var seen = Set<String>()
        var choices: [ResolutionChoice] = []
        for mode in modes.sorted(by: { $0.width > $1.width }) {
            let choice = resolution(of: mode)
            if seen.insert(choice.id).inserted {
                choices.append(choice)
            }
        }
        let current = CGDisplayCopyDisplayMode(id)
        let currentChoice = current.map { resolution(of: $0) }
        let rates = Set(modes.filter { resolution(of: $0) == currentChoice }.map { $0.refreshRate })
        return ModeInfo(choices: choices,
                        current: currentChoice,
                        rates: rates.sorted(by: >),
                        currentRate: current?.refreshRate ?? 0)
    }

    /// Đổi chế độ và để macOS nhớ luôn (giống chọn trong Cài đặt hệ thống).
    static func apply(_ target: ResolutionChoice, rate: Double?, to id: CGDirectDisplayID) -> Bool {
        let candidates = all(id).filter { resolution(of: $0) == target }
        guard !candidates.isEmpty else { return false }
        let mode: CGDisplayMode
        if let rate, let exact = candidates.first(where: { abs($0.refreshRate - rate) < 0.5 }) {
            mode = exact
        } else {
            mode = candidates.max(by: { $0.refreshRate < $1.refreshRate })!
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }
}

// MARK: - Trung tâm điều khiển màn hình

struct ExternalDisplay: Equatable, Identifiable {
    let id: CGDirectDisplayID
    var name: String
    var brightness: Float
    var usesDDC: Bool
    /// Đã thử DDC xong chưa (trước đó chưa cho chỉnh để khỏi đặt nhầm).
    var ddcChecked: Bool
}

/// Độ sáng màn tích hợp + các màn ngoài, độ phân giải, tần số quét.
@MainActor
final class DisplayCenter: ObservableObject {
    @Published private(set) var builtInBrightness: Float?
    /// Màn ngoài đang cắm, theo thứ tự macOS báo. Tắt "Mọi màn ngoài" (Cài đặt → Nhiều màn) thì chỉ màn đầu tiên.
    @Published private(set) var externals: [ExternalDisplay] = []
    @Published private(set) var modes: [CGDirectDisplayID: ModeInfo] = [:]

    /// Màn ngoài đầu tiên (HUD hai hàng khi phím độ sáng chỉnh mọi màn).
    var external: ExternalDisplay? { externals.first }

    /// Cổng DDC đã ghép với từng màn ngoài, kèm mức độ sáng tối đa của màn đó.
    private var ddc: [CGDirectDisplayID: (writer: DDCWriter, max: UInt16)] = [:]
    private var probe: Task<Void, Never>?

    init() {
        refresh()
    }

    var builtInID: CGDirectDisplayID? { BuiltInBrightness.displayID }

    var canControlAny: Bool {
        builtInBrightness != nil || externals.contains { $0.ddcChecked }
    }

    /// Màn này đã chỉnh độ sáng được chưa (màn ngoài phải thử DDC xong).
    func canControl(_ id: CGDirectDisplayID) -> Bool {
        if CGDisplayIsBuiltin(id) != 0 {
            return builtInBrightness != nil
        }
        return externals.first { $0.id == id }?.ddcChecked == true
    }

    /// Đọc lại màn đang cắm. Gọi khi mở app, khi cắm/rút màn, khi mở tab Màn hình, khi đổi "Mọi màn ngoài".
    func refresh() {
        builtInBrightness = BuiltInBrightness.get()
        var ids = DisplayList.active().filter { CGDisplayIsBuiltin($0) == 0 }
        if !AppSettings.shared.allExternalDisplays {
            ids = Array(ids.prefix(1))
        }
        guard ids != externals.map(\.id) else { return }
        // Màn vẫn còn cắm thì giữ nguyên (độ sáng, DDC đã thử); màn mới thì thử DDC.
        var previous: [CGDirectDisplayID: ExternalDisplay] = [:]
        for display in externals {
            previous[display.id] = display
        }
        externals = ids.map { id in
            previous[id] ?? ExternalDisplay(id: id, name: DisplayList.name(for: id),
                                            brightness: 1, usesDDC: false, ddcChecked: false)
        }
        ddc = ddc.filter { ids.contains($0.key) }
        if externals.contains(where: { !$0.ddcChecked }) {
            probeDDC(for: ids)
        } else {
            probe?.cancel()
        }
    }

    /// Thử nói DDC với các màn ngoài (ngoài luồng chính), ghép mỗi cổng với đúng màn.
    /// Màn không trả lời thì dùng làm tối bằng phần mềm.
    private func probeDDC(for ids: [CGDirectDisplayID]) {
        probe?.cancel()
        let targets = ids.map { DDCMatch.Display(id: $0) }
        probe = Task { @MainActor [weak self] in
            let found = await Task.detached(priority: .utility) {
                DDCMatch.match(targets)
            }.value
            guard let self, !Task.isCancelled else { return }
            for index in self.externals.indices where !self.externals[index].ddcChecked {
                let id = self.externals[index].id
                guard ids.contains(id) else { continue }
                let name = self.externals[index].name
                if let reading = found[id] {
                    self.ddc[id] = (writer: DDCWriter(service: reading.service), max: reading.max)
                    self.externals[index].brightness = Float(reading.current) / Float(reading.max)
                    self.externals[index].usesDDC = true
                    NSLog("màn ngoài %@ nói được DDC (độ sáng %ld/%ld)", name, Int(reading.current), Int(reading.max))
                } else {
                    self.externals[index].usesDDC = false
                    NSLog("màn ngoài %@ không trả lời DDC, dùng làm tối bằng phần mềm", name)
                }
                self.externals[index].ddcChecked = true
            }
        }
    }

    func setBuiltIn(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        BuiltInBrightness.set(clamped)
        builtInBrightness = clamped
    }

    func setExternal(_ id: CGDirectDisplayID, _ value: Float) {
        guard let index = externals.firstIndex(where: { $0.id == id }), externals[index].ddcChecked else { return }
        let clamped = min(max(value, 0), 1)
        if externals[index].usesDDC, let port = ddc[id] {
            port.writer.setBrightness(UInt16((clamped * Float(port.max)).rounded()))
        } else {
            // Làm tối bằng phần mềm: hạ trần màu (không xuống dưới 15% để không tối đen).
            let level = CGGammaValue(max(clamped, 0.15))
            CGSetDisplayTransferByFormula(id, 0, level, 1, 0, level, 1, 0, level, 1)
        }
        externals[index].brightness = clamped
    }

    /// Phím độ sáng khi tắt "Độ sáng từng màn": chỉnh màn tích hợp và mọi màn ngoài.
    func adjustAll(by delta: Float) {
        if let builtIn = BuiltInBrightness.get() ?? builtInBrightness {
            setBuiltIn(builtIn + delta)
        }
        for display in externals where display.ddcChecked {
            setExternal(display.id, display.brightness + delta)
        }
    }

    /// Phím độ sáng khi bật "Độ sáng từng màn": chỉ chỉnh một màn. Trả độ sáng mới; nil nếu màn đó chưa chỉnh được.
    func adjust(_ id: CGDirectDisplayID, by delta: Float) -> Float? {
        if CGDisplayIsBuiltin(id) != 0 {
            guard let current = BuiltInBrightness.get() ?? builtInBrightness else { return nil }
            setBuiltIn(current + delta)
            return builtInBrightness
        }
        guard let display = externals.first(where: { $0.id == id }), display.ddcChecked else { return nil }
        setExternal(id, display.brightness + delta)
        return externals.first { $0.id == id }?.brightness
    }

    func reloadModes() {
        var result: [CGDirectDisplayID: ModeInfo] = [:]
        for id in DisplayList.active() {
            result[id] = DisplayModes.info(for: id)
        }
        modes = result
    }

    func select(_ choice: ResolutionChoice, for id: CGDirectDisplayID) {
        _ = DisplayModes.apply(choice, rate: modes[id]?.currentRate, to: id)
        reloadModes()
    }

    func selectRate(_ rate: Double, for id: CGDirectDisplayID) {
        guard let current = modes[id]?.current else { return }
        _ = DisplayModes.apply(current, rate: rate, to: id)
        reloadModes()
    }

    /// Trả màu màn hình về như cũ (bỏ làm tối phần mềm). Gọi khi thoát app.
    func restoreSoftwareDimming() {
        CGDisplayRestoreColorSyncSettings()
    }
}
