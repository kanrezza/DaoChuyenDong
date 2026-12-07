import AppKit

/// Menu hệ thống bật ra ngay tại con trỏ (dùng cho các nút chọn trong notch).
@MainActor
enum PopupMenu {
    struct Item {
        let title: String
        let checked: Bool
        let action: () -> Void
    }

    /// NSMenuItem chỉ giữ tham chiếu yếu tới target: giữ lại ở đây cho tới lần mở menu sau.
    private static var target: PopupMenuTarget?

    static func show(_ items: [Item]) {
        guard !items.isEmpty else { return }
        let target = PopupMenuTarget(actions: items.map { $0.action })
        Self.target = target

        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, item) in items.enumerated() {
            let menuItem = NSMenuItem(title: item.title,
                                      action: #selector(PopupMenuTarget.run(_:)),
                                      keyEquivalent: "")
            menuItem.target = target
            menuItem.tag = index
            menuItem.state = item.checked ? .on : .off
            menu.addItem(menuItem)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

final class PopupMenuTarget: NSObject {
    private let actions: [() -> Void]

    init(actions: [() -> Void]) {
        self.actions = actions
    }

    @objc func run(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        actions[sender.tag]()
    }
}
