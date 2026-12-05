import AppKit
import SwiftUI

extension Notification.Name {
    static let speechMDToggleDictation = Notification.Name("SpeechMDToggleDictation")
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static private(set) weak var shared: AppDelegate?

    weak var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var statusBarController: StatusBarController?
    private var isTerminatingCompletely = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        statusBarController = StatusBarController(appDelegate: self)
        Updater.shared.checkInBackground()

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isTerminatingCompletely = true }
        }
        DispatchQueue.main.async { [weak self] in
            self?.findMainWindow()
            self?.updateActivationPolicy()
        }
    }

    private func findMainWindow() {
        guard let window = NSApp.windows.first(where: { !($0 is NSPanel) && $0 !== settingsWindow && $0.canBecomeMain }) else { return }
        mainWindow = window
        window.delegate = self
        window.isReleasedWhenClosed = false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        updateActivationPolicy()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isTerminatingCompletely { return .terminateNow }
        mainWindow?.orderOut(nil)
        updateActivationPolicy()
        return .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func showMainWindow() {
        if mainWindow == nil { findMainWindow() }
        if !UserDefaults.standard.bool(forKey: "alwaysHideFromDock") { NSApp.setActivationPolicy(.regular) }
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = t("Configurações", "Settings")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(settings: .shared))
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func updateActivationPolicy() {
        if mainWindow == nil { findMainWindow() }
        let defaults = UserDefaults.standard
        let hideWhenClosed = defaults.object(forKey: "hideFromDockWhenClosed") as? Bool ?? true
        let hidden = defaults.bool(forKey: "alwaysHideFromDock") || (!(mainWindow?.isVisible ?? false) && hideWhenClosed)
        NSApp.setActivationPolicy(hidden ? .accessory : .regular)
    }

    func terminateCompletely() {
        isTerminatingCompletely = true
        NSApp.terminate(nil)
    }
}
