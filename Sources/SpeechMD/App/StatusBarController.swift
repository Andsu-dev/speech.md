import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private weak var appDelegate: AppDelegate?

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        super.init()
        let image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "speech.md")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = "speech.md - Ditado e Transcrição"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = NSMenuItem(title: "speech.md", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        add(t("Abrir speech.md", "Open speech.md"), #selector(openMainWindow), "o", to: menu)
        add(t("Iniciar / Parar Ditado", "Start / Stop Dictation"), #selector(toggleDictation), "d", to: menu)
        add(t("Configurações…", "Settings…"), #selector(openSettings), ",", to: menu)
        menu.addItem(.separator())
        add(t("Ocultar da Dock sempre", "Always hide from Dock"), #selector(toggleAlwaysHideFromDock), to: menu)
            .state = UserDefaults.standard.bool(forKey: "alwaysHideFromDock") ? .on : .off
        menu.addItem(.separator())
        add(t("Encerrar speech.md definitivamente", "Quit speech.md completely"), #selector(quitApp), "q", to: menu)
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, _ key: String = "", to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func openMainWindow() {
        appDelegate?.showMainWindow()
    }

    @objc private func toggleDictation() {
        NotificationCenter.default.post(name: .speechMDToggleDictation, object: nil)
    }

    @objc private func openSettings() {
        appDelegate?.showSettings()
    }

    @objc private func toggleAlwaysHideFromDock() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "alwaysHideFromDock"), forKey: "alwaysHideFromDock")
        appDelegate?.updateActivationPolicy()
    }

    @objc private func quitApp() {
        appDelegate?.terminateCompletely()
    }
}
