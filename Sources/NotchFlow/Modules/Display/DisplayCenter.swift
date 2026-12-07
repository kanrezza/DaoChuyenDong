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

struct ExternalDisplay: Equatable {
    let id: CGDirectDisplayID
    var name: String
    var brightness: Float
    var usesDDC: Bool
    /// Đã thử DDC xong chưa (trước đó chưa cho chỉnh để khỏi đặt nhầm).
    var ddcChecked: Bool
}

/// Độ sáng màn tích hợp + màn ngoài, độ phân giải, tần số quét.
@MainActor
final class DisplayCenter: ObservableObject {
    @Published private(set) var builtInBrightness: Float?
    @Published private(set) var external: ExternalDisplay?
    @Published private(set) var modes: [CGDirectDisplayID: ModeInfo] = [:]

    private var ddcWriter: DDCWriter?
    private var ddcMax: UInt16 = 100
    private var probe: Task<Void, Never>?

    init() {
        refresh()
    }

    var builtInID: CGDirectDisplayID? { BuiltInBrightness.displayID }

    var canControlAny: Bool {
        builtInBrightness != nil || external?.ddcChecked == true
    }

    /// Đọc lại màn đang cắm. Gọi khi mở app, khi cắm/rút màn, khi mở tab Màn hình.
    func refresh() {
        builtInBrightness = BuiltInBrightness.get()
        guard let externalID = DisplayList.active().first(where: { CGDisplayIsBuiltin($0) == 0 }) else {
            external = nil
            ddcWriter = nil
            probe?.cancel()
            return
        }
        if external?.id == externalID { return }
        external = ExternalDisplay(id: externalID, name: DisplayList.name(for: externalID),
                                   brightness: 1, usesDDC: false, ddcChecked: false)
        probeDDC(for: externalID)
    }

    /// Thử nói DDC với màn ngoài (ngoài luồng chính). Không được thì dùng làm tối bằng phần mềm.
    private func probeDDC(for id: CGDirectDisplayID) {
        probe?.cancel()
        probe = Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .utility) { () -> (service: CFTypeRef, current: UInt16, max: UInt16)? in
                for service in DDC.externalServices() {
                    if let reading = DDC.read(service, vcp: DDC.brightness), reading.max > 0 {
                        return (service, reading.current, reading.max)
                    }
                }
                return nil
            }.value
            guard let self, !Task.isCancelled, self.external?.id == id else { return }
            if let result {
                self.ddcMax = result.max
                self.ddcWriter = DDCWriter(service: result.service)
                self.external?.brightness = Float(result.current) / Float(result.max)
                self.external?.usesDDC = true
                NSLog("NotchFlow: màn ngoài nói được DDC (độ sáng %ld/%ld)", Int(result.current), Int(result.max))
            } else {
                self.external?.usesDDC = false
                NSLog("NotchFlow: màn ngoài không trả lời DDC, dùng làm tối bằng phần mềm")
            }
            self.external?.ddcChecked = true
        }
    }

    func setBuiltIn(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        BuiltInBrightness.set(clamped)
        builtInBrightness = clamped
    }

    func setExternal(_ value: Float) {
        guard let current = external, current.ddcChecked else { return }
        let clamped = min(max(value, 0), 1)
        if current.usesDDC, let ddcWriter {
            ddcWriter.setBrightness(UInt16((clamped * Float(ddcMax)).rounded()))
        } else {
            // Làm tối bằng phần mềm: hạ trần màu (không xuống dưới 15% để không tối đen).
            let level = CGGammaValue(max(clamped, 0.15))
            CGSetDisplayTransferByFormula(current.id, 0, level, 1, 0, level, 1, 0, level, 1)
        }
        external?.brightness = clamped
    }

    /// Phím độ sáng: chỉnh cả màn tích hợp lẫn màn ngoài.
    func adjustAll(by delta: Float) {
        if let builtIn = BuiltInBrightness.get() ?? builtInBrightness {
            setBuiltIn(builtIn + delta)
        }
        if let current = external, current.ddcChecked {
            setExternal(current.brightness + delta)
        }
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
