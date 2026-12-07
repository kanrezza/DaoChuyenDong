import AppKit
import CoreAudio
import CoreMediaIO

/// Đèn báo riêng tư như iPhone: camera (chấm xanh lá) hoặc micro (chấm cam) đang được dùng.
/// Nghe sự kiện "thiết bị bắt đầu / dừng chạy" của CoreAudio và CoreMediaIO, không hỏi vòng,
/// không mở camera hay micro.
@MainActor
final class PrivacyMonitor: ObservableObject {
    @Published private(set) var cameraOn = false
    @Published private(set) var micOn = false
    /// App đang dùng micro (macOS 14 trở lên mới biết được).
    @Published private(set) var micApps: [String] = []

    /// Camera hoặc micro vừa bật: (là camera?, tên app nếu biết).
    var onStarted: ((Bool, String?) -> Void)?

    var isActive: Bool { cameraOn || micOn }

    private var running = false
    private var audioDevices: [AudioObjectID] = []
    private var cameraDevices: [CMIOObjectID] = []
    private var refreshTask: Task<Void, Never>?

    private var context: UnsafeMutableRawPointer {
        Unmanaged.passUnretained(self).toOpaque()
    }

    // MARK: - Bật / tắt

    func start() {
        guard !running else { return }
        running = true
        var audioList = Self.audioAddress(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &audioList, audioPropertyChanged, context)
        if #available(macOS 14.0, *) {
            var processes = Self.audioAddress(kAudioHardwarePropertyProcessObjectList)
            AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &processes, audioPropertyChanged, context)
        }
        var cameraList = Self.cmioAddress(kCMIOHardwarePropertyDevices)
        CMIOObjectAddPropertyListener(CMIOObjectID(kCMIOObjectSystemObject), &cameraList, cameraPropertyChanged, context)
        attachDevices()
        // Trạng thái lúc vừa bật: ghi nhận, không báo.
        refreshNow(announce: false)
    }

    func stop() {
        guard running else { return }
        running = false
        refreshTask?.cancel()
        detachDevices()
        var audioList = Self.audioAddress(kAudioHardwarePropertyDevices)
        AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &audioList, audioPropertyChanged, context)
        if #available(macOS 14.0, *) {
            var processes = Self.audioAddress(kAudioHardwarePropertyProcessObjectList)
            AudioObjectRemovePropertyListener(AudioObjectID(kAudioObjectSystemObject), &processes, audioPropertyChanged, context)
        }
        var cameraList = Self.cmioAddress(kCMIOHardwarePropertyDevices)
        CMIOObjectRemovePropertyListener(CMIOObjectID(kCMIOObjectSystemObject), &cameraList, cameraPropertyChanged, context)
        if cameraOn { cameraOn = false }
        if micOn { micOn = false }
        if !micApps.isEmpty { micApps = [] }
    }

    /// Gọi từ hàm nghe của CoreAudio / CoreMediaIO: gom các sự kiện liền nhau, 0,3 giây sau mới đọc.
    fileprivate func scheduleRefresh() {
        guard running else { return }
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self, self.running else { return }
            // Cắm/rút micro hay camera: gắn lại hàm nghe cho danh sách thiết bị mới.
            if Self.inputDevices() != self.audioDevices || Self.cameraIDs() != self.cameraDevices {
                self.attachDevices()
            }
            self.refreshNow(announce: true)
        }
    }

    // MARK: - Thiết bị

    private func attachDevices() {
        detachDevices()
        audioDevices = Self.inputDevices()
        for device in audioDevices {
            var address = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
            AudioObjectAddPropertyListener(device, &address, audioPropertyChanged, context)
        }
        cameraDevices = Self.cameraIDs()
        for device in cameraDevices {
            var address = Self.cmioAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
            CMIOObjectAddPropertyListener(device, &address, cameraPropertyChanged, context)
        }
    }

    private func detachDevices() {
        for device in audioDevices {
            var address = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere)
            AudioObjectRemovePropertyListener(device, &address, audioPropertyChanged, context)
        }
        for device in cameraDevices {
            var address = Self.cmioAddress(kCMIODevicePropertyDeviceIsRunningSomewhere)
            CMIOObjectRemovePropertyListener(device, &address, cameraPropertyChanged, context)
        }
        audioDevices = []
        cameraDevices = []
    }

    private func refreshNow(announce: Bool) {
        let camera = cameraDevices.contains { Self.cmioUInt32($0, kCMIODevicePropertyDeviceIsRunningSomewhere) == 1 }
        let apps = Self.appsUsingMicrophone()
        let mic: Bool
        if let apps {
            mic = !apps.isEmpty
        } else {
            // macOS 13: không biết app nào, xem micro rời (thiết bị chỉ có đầu vào) có đang chạy không.
            mic = audioDevices.contains { device in
                !Self.hasStreams(device, scope: kAudioObjectPropertyScopeOutput)
                    && Self.audioUInt32(device, kAudioDevicePropertyDeviceIsRunningSomewhere) == 1
            }
        }
        let cameraStarted = camera && !cameraOn
        let micStarted = mic && !micOn
        if camera != cameraOn { cameraOn = camera }
        if mic != micOn { micOn = mic }
        let names = apps ?? []
        if names != micApps { micApps = names }

        guard announce else { return }
        if cameraStarted {
            onStarted?(true, nil)
        } else if micStarted, !camera {
            onStarted?(false, names.first)
        }
    }

    /// App đang ghi âm từ micro (macOS 14+). nil: macOS cũ, không biết được.
    /// Bỏ qua tiến trình hệ thống chạy nền (vd "Hey Siri" luôn nghe) vì iPhone/macOS cũng không báo những cái đó.
    private static func appsUsingMicrophone() -> [String]? {
        guard #available(macOS 14.0, *) else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var names: [String] = []
        for process in audioIDs(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) {
            guard audioUInt32(process, kAudioProcessPropertyIsRunningInput) == 1,
                  let pid = audioPID(process), pid != ownPID,
                  let app = NSRunningApplication(processIdentifier: pid) else { continue }
            let bundleID = app.bundleIdentifier ?? ""
            if bundleID.hasPrefix("com.apple."), app.activationPolicy == .prohibited { continue }
            var name = app.localizedName ?? bundleID
            // "Google Chrome Helper (Renderer)" → "Google Chrome".
            if let range = name.range(of: " Helper") {
                name = String(name[..<range.lowerBound])
            }
            if !name.isEmpty, !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }

    // MARK: - CoreAudio

    private static func audioAddress(_ selector: AudioObjectPropertySelector,
                                     scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func audioIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var address = audioAddress(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == OSStatus(noErr), size > 0 else {
            return []
        }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == OSStatus(noErr) else { return [] }
        return ids
    }

    private static func audioUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = audioAddress(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == OSStatus(noErr) else { return nil }
        return value
    }

    @available(macOS 14.0, *)
    private static func audioPID(_ process: AudioObjectID) -> pid_t? {
        var address = audioAddress(kAudioProcessPropertyPID)
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &pid) == OSStatus(noErr) else { return nil }
        return pid
    }

    private static func hasStreams(_ device: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var address = audioAddress(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == OSStatus(noErr) && size > 0
    }

    /// Mọi thiết bị có đầu vào (micro trong máy, AirPods, micro USB…).
    private static func inputDevices() -> [AudioObjectID] {
        audioIDs(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
            .filter { hasStreams($0, scope: kAudioObjectPropertyScopeInput) }
    }

    // MARK: - CoreMediaIO (camera)

    private static func cmioAddress<T: BinaryInteger>(_ selector: T) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(selector),
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private static func cameraIDs() -> [CMIOObjectID] {
        var address = cmioAddress(kCMIOHardwarePropertyDevices)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == OSStatus(noErr), size > 0 else {
            return []
        }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &ids) == OSStatus(noErr) else {
            return []
        }
        return ids
    }

    private static func cmioUInt32<T: BinaryInteger>(_ object: CMIOObjectID, _ selector: T) -> UInt32? {
        var address = cmioAddress(selector)
        var value: UInt32 = 0
        var used: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        guard CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, &value) == OSStatus(noErr) else {
            return nil
        }
        return value
    }
}

// Hàm nghe kiểu C (gỡ ra được chính xác, khác với kiểu block). Chạy trên luồng của CoreAudio / CMIO,
// nên chỉ chuyển về luồng chính rồi đọc lại.
private let audioPropertyChanged: AudioObjectPropertyListenerProc = { _, _, _, clientData in
    guard let clientData else { return OSStatus(noErr) }
    let monitor = Unmanaged<PrivacyMonitor>.fromOpaque(clientData).takeUnretainedValue()
    Task { @MainActor in
        monitor.scheduleRefresh()
    }
    return OSStatus(noErr)
}

private let cameraPropertyChanged: CMIOObjectPropertyListenerProc = { _, _, _, clientData in
    guard let clientData else { return OSStatus(noErr) }
    let monitor = Unmanaged<PrivacyMonitor>.fromOpaque(clientData).takeUnretainedValue()
    Task { @MainActor in
        monitor.scheduleRefresh()
    }
    return OSStatus(noErr)
}
