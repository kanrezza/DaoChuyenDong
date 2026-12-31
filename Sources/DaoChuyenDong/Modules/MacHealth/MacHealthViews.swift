import AppKit
import SwiftUI

/// Bấm ô Máy: mở Spotless (app sức khoẻ máy của bạn); chưa cài thì mở Activity Monitor.
@MainActor
enum HealthApps {
    static func open() {
        let workspace = NSWorkspace.shared
        for bundleID in ["local.donmac.app", "com.apple.ActivityMonitor"] {
            if let url = workspace.urlForApplication(withBundleIdentifier: bundleID) {
                workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
    }
}

/// Định dạng số theo kiểu Việt Nam (dấu phẩy thập phân) và giống cách macOS đếm dung lượng.
enum HealthFormat {
    static func cpu(_ snapshot: MacHealthSnapshot?) -> String {
        guard let cpu = snapshot?.cpu else { return "—" }
        return "\(Int((cpu * 100).rounded()))%"
    }

    /// RAM tính theo GB nhị phân như Activity Monitor.
    static func ram(_ snapshot: MacHealthSnapshot?) -> String {
        guard let s = snapshot, s.memoryUsed > 0 else { return "—" }
        let gb = Double(s.memoryUsed) / 1_073_741_824
        return String(format: "%.1f GB", gb).replacingOccurrences(of: ".", with: ",")
    }

    /// Ổ đĩa tính theo GB thập phân như Finder.
    static func diskFree(_ snapshot: MacHealthSnapshot?) -> String {
        guard let free = snapshot?.diskFree else { return "—" }
        return "\(free / 1_000_000_000) GB"
    }

    static func battery(_ snapshot: MacHealthSnapshot?) -> String {
        guard let b = snapshot?.battery else { return "—" }
        return "\(b.percent)%"
    }

    static func batteryNote(_ snapshot: MacHealthSnapshot?) -> String {
        guard let b = snapshot?.battery else { return "Không đọc được pin" }
        if b.charging { return "Đang sạc" }
        if b.pluggedIn { return "Đã cắm sạc" }
        guard let minutes = b.minutesLeft else { return "Đang ước tính…" }
        let hours = minutes / 60
        let rest = minutes % 60
        return hours > 0 ? "Còn ~\(hours) giờ \(rest) phút" : "Còn ~\(rest) phút"
    }

    static func batteryIcon(_ snapshot: MacHealthSnapshot?) -> String {
        guard let b = snapshot?.battery else { return "battery.0" }
        if b.charging { return "bolt.fill" }
        switch b.percent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    static func batteryTint(_ snapshot: MacHealthSnapshot?) -> Color {
        guard let b = snapshot?.battery else { return .gray }
        if b.charging || b.pluggedIn { return .green }
        return b.percent <= 20 ? .red : .green
    }

    static func ramTint(_ snapshot: MacHealthSnapshot?) -> Color {
        switch snapshot?.pressure {
        case .critical: return .red
        case .warning: return .yellow
        default: return .green
        }
    }

    static func ramFraction(_ snapshot: MacHealthSnapshot?) -> Double {
        guard let s = snapshot, s.memoryTotal > 0 else { return 0 }
        return min(1, Double(s.memoryUsed) / Double(s.memoryTotal))
    }

    static func diskUsedFraction(_ snapshot: MacHealthSnapshot?) -> Double {
        guard let free = snapshot?.diskFree, let total = snapshot?.diskTotal, total > 0 else { return 0 }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }
}

// MARK: - Hàng số liệu khi xem nhanh

struct HealthPeekRow: View {
    @ObservedObject var health: MacHealthMonitor

    var body: some View {
        let s = health.snapshot
        HStack(spacing: 0) {
            StatPill(icon: "cpu", tint: .blue, value: HealthFormat.cpu(s), label: "CPU")
            Spacer(minLength: sc(6))
            StatPill(icon: "memorychip", tint: HealthFormat.ramTint(s), value: HealthFormat.ram(s), label: "RAM")
            Spacer(minLength: sc(6))
            StatPill(icon: HealthFormat.batteryIcon(s), tint: HealthFormat.batteryTint(s),
                     value: HealthFormat.battery(s), label: "Pin")
            Spacer(minLength: sc(6))
            StatPill(icon: "internaldrive", tint: .orange, value: HealthFormat.diskFree(s), label: "SSD trống")
        }
        .frame(height: sc(40))
    }
}

struct StatPill: View {
    let icon: String
    let tint: Color
    let value: String
    let label: String

    var body: some View {
        HStack(spacing: sc(7)) {
            Image(systemName: icon)
                .font(.system(size: sc(11), weight: .bold))
                .foregroundStyle(.white)
                .frame(width: sc(26), height: sc(26))
                .background(Circle().fill(tint))
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: sc(14), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                Text(label)
                    .font(.system(size: sc(10), weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Ô trong phần mở rộng

/// Ba vòng kiểu Apple Watch: CPU (xanh dương), RAM (xanh lá/vàng/đỏ theo áp lực), SSD đã dùng (cam).
/// Bấm vào để mở Spotless xem chi tiết.
struct MachineTile: View {
    @ObservedObject var health: MacHealthMonitor
    /// Ổ ngoài đang gắn: hiện một dòng tốc độ dưới SSD (ổ cắm sau cùng).
    var drives: [DriveWatcher.Drive] = []

    var body: some View {
        let s = health.snapshot
        Button {
            HealthApps.open()
        } label: {
            HStack(spacing: sc(12)) {
                ZStack {
                    Ring(fraction: s?.cpu ?? 0, color: .blue, diameter: sc(58), lineWidth: sc(5))
                    Ring(fraction: HealthFormat.ramFraction(s), color: HealthFormat.ramTint(s), diameter: sc(42), lineWidth: sc(5))
                    Ring(fraction: HealthFormat.diskUsedFraction(s), color: .orange, diameter: sc(26), lineWidth: sc(5))
                }
                .frame(width: sc(58), height: sc(58))
                VStack(alignment: .leading, spacing: sc(5)) {
                    LegendLine(name: "CPU", value: HealthFormat.cpu(s), color: .blue)
                    LegendLine(name: "RAM", value: HealthFormat.ram(s), color: HealthFormat.ramTint(s))
                    LegendLine(name: "SSD", value: HealthFormat.diskFree(s), color: .orange)
                    if let drive = drives.last {
                        DriveLine(drive: drive, others: drives.count - 1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, sc(13))
            .padding(.vertical, sc(12))
            .background(RoundedRectangle(cornerRadius: TileStyle.radius, style: .continuous).fill(TileStyle.fill))
            .contentShape(RoundedRectangle(cornerRadius: TileStyle.radius, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .help("Mở Spotless để xem chi tiết")
    }
}

/// Một dòng gọn cho ổ cắm ngoài: biểu tượng ổ và tốc độ; cam nếu SSD đang chạy chậm vì cáp/cổng.
struct DriveLine: View {
    let drive: DriveWatcher.Drive
    let others: Int

    var body: some View {
        let slow = drive.isSlowerThanItCouldBe
        HStack(spacing: sc(5)) {
            Image(systemName: "externaldrive.fill")
                .font(.system(size: sc(10), weight: .semibold))
                .foregroundStyle(slow ? Color.orange : Color(white: 0.62))
                .frame(width: sc(28), alignment: .leading)
            Text(drive.connection.shortLabel + (others > 0 ? " +\(others)" : ""))
                .foregroundStyle(slow ? Color.orange : Color.white)
                .monospacedDigit()
        }
        .font(.system(size: sc(11.5), weight: .semibold))
        .lineLimit(1)
        .help("\(drive.name): \(drive.connection.label ?? "không rõ chuẩn kết nối")"
              + (slow ? " (chậm hơn mức ổ chạy được: thử cáp hoặc cổng khác)" : ""))
    }
}

struct Ring: View {
    let fraction: Double
    let color: Color
    let diameter: CGFloat
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.5), value: fraction)
        }
        .frame(width: diameter - lineWidth, height: diameter - lineWidth)
    }
}

struct LegendLine: View {
    let name: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: sc(5)) {
            Text(name)
                .foregroundStyle(color)
                .frame(width: sc(28), alignment: .leading)
            Text(value)
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .font(.system(size: sc(11.5), weight: .semibold))
        .lineLimit(1)
    }
}

struct BatteryTile: View {
    @ObservedObject var health: MacHealthMonitor

    var body: some View {
        let s = health.snapshot
        VStack(alignment: .leading, spacing: sc(6)) {
            TileHeader(icon: HealthFormat.batteryIcon(s), title: "Pin", tint: HealthFormat.batteryTint(s))
            Text(HealthFormat.battery(s))
                .font(TileStyle.value)
                .monospacedDigit()
                .foregroundStyle(.white)
            Spacer(minLength: 0)
            Text(HealthFormat.batteryNote(s))
                .font(TileStyle.detail)
                .foregroundStyle(TileStyle.detailColor)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(height: sc(24), alignment: .bottomLeading)
        }
        .compactTile()
    }
}
