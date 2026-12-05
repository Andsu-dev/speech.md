import AppKit
import SwiftUI

@MainActor
enum PopUpMenu {
    struct Item {
        let title: String
        var isOn = false
        var isEnabled = true
        let action: () -> Void
    }

    static func show(_ items: [Item], from anchor: NSView) {
        let target = MenuTarget { items[$0].action() }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, item) in items.enumerated() {
            let entry = NSMenuItem(title: item.title, action: #selector(MenuTarget.pick(_:)), keyEquivalent: "")
            entry.target = target
            entry.tag = index
            entry.state = item.isOn ? .on : .off
            entry.isEnabled = item.isEnabled
            menu.addItem(entry)
        }
        DispatchQueue.main.async {
            withExtendedLifetime(target) {
                _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: anchor)
            }
        }
    }
}

final class MenuAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct MenuAnchor: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor
private final class MenuTarget: NSObject {
    private let handler: (Int) -> Void

    init(handler: @escaping (Int) -> Void) {
        self.handler = handler
    }

    @objc func pick(_ sender: NSMenuItem) {
        handler(sender.tag)
    }
}
