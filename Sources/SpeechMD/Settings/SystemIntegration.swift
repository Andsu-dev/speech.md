import AVFoundation
import AppKit
import ApplicationServices
import CoreGraphics

enum SystemPermission: String, CaseIterable, Identifiable {
    case microphone, screenRecording, accessibility

    var id: Self { self }

    var title: String {
        switch self {
        case .microphone: t("Microfone", "Microphone")
        case .screenRecording: t("Gravação de tela", "Screen recording")
        case .accessibility: t("Acessibilidade", "Accessibility")
        }
    }

    var reason: String {
        switch self {
        case .microphone: t("Transcrever a sua voz.", "Transcribe your voice.")
        case .screenRecording: t("Capturar o áudio dos outros participantes da reunião.", "Capture the audio of the other people in the meeting.")
        case .accessibility: t("Colar o texto ditado no app em foco.", "Paste the dictated text into the focused app.")
        }
    }

    var isGranted: Bool {
        switch self {
        case .microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        case .screenRecording: CGPreflightScreenCaptureAccess()
        case .accessibility: AXIsProcessTrusted()
        }
    }

    func request() {
        switch self {
        case .microphone:
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }
}

enum Feedback {
    case start, finish, warning

    @MainActor
    func play(sound: Bool, haptic: Bool) {
        if sound, let effect = NSSound(named: self == .start ? "Tink" : self == .finish ? "Pop" : "Basso") {
            effect.volume = 0.25
            effect.play()
        }
        if haptic {
            NSHapticFeedbackManager.defaultPerformer.perform(self == .warning ? .levelChange : .alignment, performanceTime: .now)
        }
    }
}

enum GlobeKeyAction {
    static func disable() {
        let domain = "com.apple.HIToolbox" as CFString
        CFPreferencesSetValue("AppleFnUsageType" as CFString, 0 as NSNumber, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.apple.keyboard.fnstatedidchange"), object: nil, userInfo: nil, deliverImmediately: true
        )
    }
}
