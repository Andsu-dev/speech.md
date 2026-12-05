import AppKit
import CoreAudio
import Foundation

enum MeetingDetectionMode: String, CaseIterable, Identifiable {
    case off
    case notify
    case autoRecord

    var id: Self { self }

    var label: String {
        switch self {
        case .off: t("Desligado", "Off")
        case .notify: t("Avisar", "Notify")
        case .autoRecord: t("Gravar sozinho", "Auto-record")
        }
    }
}

struct DetectedCall: Equatable {
    let appName: String?
}

@MainActor
final class MeetingDetector {
    var onCallStarted: ((DetectedCall) -> Void)?
    var onCallEnded: (() -> Void)?

    private(set) var activeCall: DetectedCall?

    private struct Listener {
        let object: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }

    private var systemListeners: [Listener] = []
    private var deviceListeners: [Listener] = []
    private var pendingTransition: Task<Void, Never>?

    private static let startDelay: Duration = .seconds(1)
    private static let endDelay: Duration = .seconds(2)

    var isRunning: Bool { !systemListeners.isEmpty }

    func start() {
        guard !isRunning else { return }
        let system = AudioObjectID(kAudioObjectSystemObject)
        systemListeners = [
            addListener(to: system, selector: kAudioHardwarePropertyDefaultInputDevice) { $0.rebind() },
            addListener(to: system, selector: kAudioHardwarePropertyProcessObjectList) { $0.rebind() }
        ].compactMap(\.self)
        rebind()
    }

    func stop() {
        pendingTransition?.cancel()
        pendingTransition = nil
        removeAll(&deviceListeners)
        removeAll(&systemListeners)
        activeCall = nil
    }

    private func rebind() {
        removeAll(&deviceListeners)
        var listeners: [Listener?] = []
        if let device = Self.defaultInputDevice() {
            listeners.append(
                addListener(to: device, selector: kAudioDevicePropertyDeviceIsRunningSomewhere) { $0.evaluate() }
            )
        }
        for process in Self.processObjects() {
            listeners.append(
                addListener(to: process, selector: kAudioProcessPropertyIsRunningInput) { $0.evaluate() }
            )
        }
        deviceListeners = listeners.compactMap(\.self)
        evaluate()
    }

    private func evaluate() {
        let isCallLive = currentCall() != nil
        guard isCallLive != (activeCall != nil) else {
            pendingTransition?.cancel()
            pendingTransition = nil
            return
        }
        guard pendingTransition == nil else { return }
        pendingTransition = Task { [weak self] in
            try? await Task.sleep(for: isCallLive ? Self.startDelay : Self.endDelay)
            guard !Task.isCancelled, let self else { return }
            pendingTransition = nil
            settle()
        }
    }

    private func settle() {
        let call = currentCall()
        switch (activeCall, call) {
        case (nil, let call?):
            activeCall = call
            onCallStarted?(call)
        case (.some, nil):
            activeCall = nil
            onCallEnded?()
        default:
            break
        }
    }

    private func currentCall() -> DetectedCall? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier

        var known: [(app: KnownApp, pid: pid_t)] = []
        var hasUnknownApp = false

        for process in Self.processObjects() {
            guard Self.readUInt32(process, kAudioProcessPropertyIsRunningInput) != 0 else { continue }
            let pid = Self.readPID(process)
            guard pid != ownPID else { continue }
            let bundleID = Self.readString(process, kAudioProcessPropertyBundleID) ?? ""
            guard bundleID != ownBundleID, !Self.isIgnored(bundleID) else { continue }

            if let app = KnownApp.match(bundleID) {
                known.append((app, pid))
            } else if NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular {
                hasUnknownApp = true
            }
        }

        let frontmost = known.first { entry in
            entry.pid == frontmostPID || entry.app.ownerPIDs.contains(frontmostPID ?? -1)
        }
        if let best = frontmost ?? known.first {
            return DetectedCall(appName: best.app.displayName)
        }
        return hasUnknownApp ? DetectedCall(appName: nil) : nil
    }

    private static let ignoredPrefixes = [
        "com.apple.corespeechd",
        "com.apple.assistantd",
        "com.apple.Siri",
        "com.apple.SpeechRecognitionCore",
        "com.apple.speech",
        "com.apple.dictation",
        "com.apple.controlcenter",
        "com.apple.accessibility"
    ]

    private static func isIgnored(_ bundleID: String) -> Bool {
        ignoredPrefixes.contains { bundleID.hasPrefix($0) }
    }

    private func addListener(
        to object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        handler: @escaping @MainActor (MeetingDetector) -> Void
    ) -> Listener? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { @Sendable [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                handler(self)
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(object, &address, .main, block)
        guard status == noErr else { return nil }
        return Listener(object: object, address: address, block: block)
    }

    private func removeAll(_ listeners: inout [Listener]) {
        for var listener in listeners {
            AudioObjectRemovePropertyListenerBlock(listener.object, &listener.address, .main, listener.block)
        }
        listeners.removeAll()
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func defaultInputDevice() -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyDefaultInputDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        )
        guard status == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }

    private static func processObjects() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else {
            return []
        }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func readUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var address = address(selector)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    private static func readPID(_ object: AudioObjectID) -> pid_t {
        var address = address(kAudioProcessPropertyPID)
        var value: pid_t = -1
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return -1 }
        return value
    }

    private static func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

private struct KnownApp {
    let prefixes: [String]
    let name: String
    var browserBundleID: String?

    static let all: [KnownApp] = [
        KnownApp(prefixes: ["us.zoom.xos", "zoom.us"], name: "Zoom"),
        KnownApp(prefixes: ["com.microsoft.teams2", "com.microsoft.teams"], name: "Teams"),
        KnownApp(prefixes: ["com.tinyspeck.slackmacgap"], name: "Slack"),
        KnownApp(prefixes: ["com.apple.FaceTime", "com.apple.avconferenced"], name: "FaceTime"),
        KnownApp(prefixes: ["com.hnc.Discord"], name: "Discord"),
        KnownApp(prefixes: ["com.cisco.webexmeetingsapp", "Cisco-Systems.Spark"], name: "Webex"),
        KnownApp(prefixes: ["com.google.Chrome"], name: "Chrome", browserBundleID: "com.google.Chrome"),
        KnownApp(prefixes: ["com.apple.Safari", "com.apple.WebKit.GPU"], name: "Safari", browserBundleID: "com.apple.Safari"),
        KnownApp(prefixes: ["company.thebrowser.Browser"], name: "Arc", browserBundleID: "company.thebrowser.Browser"),
        KnownApp(prefixes: ["company.thebrowser.dia"], name: "Dia", browserBundleID: "company.thebrowser.dia"),
        KnownApp(prefixes: ["com.microsoft.edgemac"], name: "Edge", browserBundleID: "com.microsoft.edgemac"),
        KnownApp(prefixes: ["com.brave.Browser"], name: "Brave", browserBundleID: "com.brave.Browser"),
        KnownApp(prefixes: ["org.mozilla.firefox"], name: "Firefox", browserBundleID: "org.mozilla.firefox"),
        KnownApp(prefixes: ["com.operasoftware.Opera"], name: "Opera", browserBundleID: "com.operasoftware.Opera"),
        KnownApp(prefixes: ["com.vivaldi.Vivaldi"], name: "Vivaldi", browserBundleID: "com.vivaldi.Vivaldi")
    ]

    static func match(_ bundleID: String) -> KnownApp? {
        all.first { app in app.prefixes.contains { bundleID.hasPrefix($0) } }
    }

    @MainActor
    var ownerPIDs: [pid_t] {
        let bundleID = browserBundleID ?? prefixes[0]
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).map(\.processIdentifier)
    }

    @MainActor
    var displayName: String {
        guard browserBundleID != nil else { return name }
        return hasGoogleMeetWindow ? "Google Meet" : name
    }

    @MainActor
    private var hasGoogleMeetWindow: Bool {
        let owners = Set(ownerPIDs)
        guard !owners.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return windows.contains { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, owners.contains(pid),
                  let title = window[kCGWindowName as String] as? String else { return false }
            return title.hasPrefix("Meet ") || title.contains("meet.google.com")
        }
    }
}
