import AppKit
import SwiftUI

private let dropBlue = Color(red: 0.25, green: 0.61, blue: 1)

/// Tab Kệ file trong phần mở rộng.
struct ShelfView: View {
    @ObservedObject var shelf: FileShelf
    let targeted: Bool
    let onDragOut: () -> Void

    var body: some View {
        if shelf.items.isEmpty {
            DropHint(targeted: targeted)
        } else {
            VStack(alignment: .leading, spacing: sc(8)) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: sc(10)) {
                        ForEach(shelf.items) { item in
                            ShelfItemView(item: item, shelf: shelf, onDragOut: onDragOut)
                        }
                    }
                }
                HStack(spacing: sc(8)) {
                    Text("\(shelf.items.count) mục · chỉ lưu đường dẫn, không sao chép file")
                        .font(.system(size: sc(11), weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button {
                        shelf.clear()
                    } label: {
                        Text("Xoá kệ")
                            .font(.system(size: sc(11), weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, sc(10))
                            .padding(.vertical, sc(4))
                            .background(Capsule().fill(Color(white: 0.2)))
                    }
                    .buttonStyle(.plain)
                    .help("Chỉ bỏ danh sách trên kệ, file của bạn vẫn nguyên chỗ cũ")
                }
            }
            .padding(sc(6))
            .overlay(
                RoundedRectangle(cornerRadius: sc(20), style: .continuous)
                    .stroke(targeted ? dropBlue : Color.clear, lineWidth: sc(2))
            )
        }
    }
}

struct DropHint: View {
    let targeted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: sc(20), style: .continuous)
            .strokeBorder(targeted ? dropBlue : Color(white: 0.3),
                          style: StrokeStyle(lineWidth: sc(1.5), dash: [6, 5]))
            .background(
                RoundedRectangle(cornerRadius: sc(20), style: .continuous)
                    .fill(targeted ? dropBlue.opacity(0.12) : Color.clear)
            )
            .overlay(
                VStack(spacing: sc(6)) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: sc(24), weight: .semibold))
                        .foregroundStyle(targeted ? dropBlue : Color(white: 0.6))
                    Text(targeted ? "Thả vào để giữ tạm" : "Kéo file vào notch để giữ tạm")
                        .font(.system(size: sc(13), weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Chỉ lưu đường dẫn, không sao chép file")
                        .font(.system(size: sc(11), weight: .medium))
                        .foregroundStyle(.secondary)
                }
            )
    }
}

struct ShelfItemView: View {
    let item: FileShelf.Item
    let shelf: FileShelf
    let onDragOut: () -> Void

    var body: some View {
        let exists = item.exists
        VStack(spacing: sc(5)) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                .resizable()
                .frame(width: sc(44), height: sc(44))
            Text(item.name)
                .font(.system(size: sc(11), weight: .medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
            Text(exists ? item.sizeText : "Không còn ở chỗ cũ")
                .font(.system(size: sc(10), weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(sc(8))
        .frame(width: sc(108), height: sc(118))
        .background(RoundedRectangle(cornerRadius: sc(16), style: .continuous).fill(Color(white: 0.11)))
        .overlay(alignment: .topTrailing) {
            Button {
                shelf.remove(item)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: sc(13)))
                    .foregroundStyle(Color(white: 0.55))
            }
            .buttonStyle(.plain)
            .padding(sc(5))
            .help("Bỏ khỏi kệ (file vẫn giữ nguyên)")
        }
        .opacity(exists ? 1 : 0.45)
        .onDrag {
            onDragOut()
            return NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
        }
        .onTapGesture(count: 2) {
            shelf.open(item)
        }
        .contextMenu {
            Button("Mở") { shelf.open(item) }
            Button("Hiện trong Finder") { shelf.reveal(item) }
            Divider()
            Button("Bỏ khỏi kệ") { shelf.remove(item) }
        }
        .help(item.path)
    }
}
