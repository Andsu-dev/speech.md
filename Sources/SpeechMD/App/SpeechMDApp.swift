import SwiftUI

@main
struct SpeechMDApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var meetings = MeetingSession()

    var body: some Scene {
        Window("speech.md", id: "main") {
            NotetakerShell(model: meetings)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(t("Configurações…", "Settings…")) { appDelegate.showSettings() }
                    .keyboardShortcut(",")
            }
        }
    }
}
