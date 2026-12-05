import AppKit
import Observation

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var label: String {
        switch self {
        case .system: t("Sistema", "System")
        case .light: t("Claro", "Light")
        case .dark: t("Escuro", "Dark")
        }
    }

    @MainActor
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var hotkey: HotkeyBinding {
        didSet { defaults.set(try? JSONEncoder().encode(hotkey), forKey: "hotkey") }
    }
    var localeIdentifier: String {
        didSet {
            defaults.set(localeIdentifier, forKey: "localeIdentifier")
            Language.isEnglish = localeIdentifier.hasPrefix("en")
        }
    }
    var appearance: AppAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            appearance.apply()
        }
    }
    var recognitionMode: RecognitionMode {
        didSet { defaults.set(recognitionMode.rawValue, forKey: "recognitionMode") }
    }
    var inputDeviceUID: String { didSet { defaults.set(inputDeviceUID, forKey: "inputDeviceUID") } }
    var captureSystemAudio: Bool { didSet { defaults.set(captureSystemAudio, forKey: "captureSystemAudio") } }
    var showIsland: Bool { didSet { defaults.set(showIsland, forKey: "showIsland") } }
    var islandAlwaysVisible: Bool { didSet { defaults.set(islandAlwaysVisible, forKey: "islandAlwaysVisible") } }
    var formatAsMarkdown: Bool { didSet { defaults.set(formatAsMarkdown, forKey: "formatAsMarkdown") } }
    var softenLanguage: Bool { didSet { defaults.set(softenLanguage, forKey: "softenLanguage") } }
    var polishTerms: Bool { didSet { defaults.set(polishTerms, forKey: "polishTerms") } }
    var soundFeedback: Bool { didSet { defaults.set(soundFeedback, forKey: "soundFeedback") } }
    var hapticFeedback: Bool { didSet { defaults.set(hapticFeedback, forKey: "hapticFeedback") } }
    var meetingDetection: MeetingDetectionMode {
        didSet { defaults.set(meetingDetection.rawValue, forKey: "meetingDetection") }
    }
    var hideFromDockWhenClosed: Bool {
        didSet {
            defaults.set(hideFromDockWhenClosed, forKey: "hideFromDockWhenClosed")
            AppDelegate.shared?.updateActivationPolicy()
        }
    }
    var alwaysHideFromDock: Bool {
        didSet {
            defaults.set(alwaysHideFromDock, forKey: "alwaysHideFromDock")
            AppDelegate.shared?.updateActivationPolicy()
        }
    }

    private let defaults = UserDefaults.standard

    init() {
        let defaults = UserDefaults.standard
        func bool(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        hotkey = defaults.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(HotkeyBinding.self, from: $0) } ?? .fn
        localeIdentifier = defaults.string(forKey: "localeIdentifier") ?? "pt-BR"
        appearance = defaults.string(forKey: "appearance").flatMap(AppAppearance.init(rawValue:)) ?? .system
        recognitionMode = defaults.string(forKey: "recognitionMode").flatMap(RecognitionMode.init(rawValue:)) ?? .quality
        inputDeviceUID = defaults.string(forKey: "inputDeviceUID") ?? ""
        captureSystemAudio = bool("captureSystemAudio", true)
        showIsland = bool("showIsland", true)
        islandAlwaysVisible = bool("islandAlwaysVisible", false)
        formatAsMarkdown = bool("formatAsMarkdown", true)
        softenLanguage = bool("softenLanguage", false)
        polishTerms = bool("polishTerms", true)
        soundFeedback = bool("soundFeedback", true)
        hapticFeedback = bool("hapticFeedback", true)
        hideFromDockWhenClosed = bool("hideFromDockWhenClosed", true)
        alwaysHideFromDock = bool("alwaysHideFromDock", false)
        meetingDetection = defaults.string(forKey: "meetingDetection").flatMap(MeetingDetectionMode.init(rawValue:)) ?? .notify
        Language.isEnglish = localeIdentifier.hasPrefix("en")
        appearance.apply()
    }
}
