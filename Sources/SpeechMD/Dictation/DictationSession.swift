import AppKit
import ApplicationServices
import Observation

struct Dictation: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let createdAt = Date()
}

@MainActor
@Observable
final class DictationSession {
    enum State: Equatable {
        case idle, starting, listening, failed(String)
    }

    var state: State = .idle
    var liveText = ""
    var history: [Dictation] = []
    var isRunning: Bool { state == .listening || state == .starting }

    var onFinish: ((_ text: String, _ needsCopy: Bool) -> Void)?
    var onFailure: ((String) -> Void)?

    private var pipeline: SpeechPipeline?
    private var startTask: Task<Void, Never>?
    private var targetApp: NSRunningApplication?
    private var expand: (String) -> String = { $0 }
    private var polish = PolishOptions()
    private var localeIdentifier = "pt-BR"

    func start(
        localeIdentifier: String,
        mode: RecognitionMode,
        inputDeviceUID: String,
        contextualTerms: [String],
        polish: PolishOptions,
        expand: @escaping (String) -> String
    ) {
        guard !isRunning else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication
        targetApp = frontmost?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : frontmost
        self.expand = expand
        self.polish = polish
        self.localeIdentifier = localeIdentifier
        TextPolish.prewarm(polish)
        state = .starting
        liveText = ""

        startTask = Task(priority: .userInitiated) {
            do {
                let pipeline = SpeechPipeline(
                    localeIdentifier: localeIdentifier,
                    mode: mode,
                    inputDeviceUID: inputDeviceUID.isEmpty ? nil : inputDeviceUID,
                    contextualTerms: contextualTerms
                )
                self.pipeline = pipeline
                try await pipeline.startMicrophone { event in
                    guard self.liveText != event.text else { return }
                    self.liveText = event.text
                }
                guard !Task.isCancelled else { return }
                state = .listening
            } catch {
                state = .failed(error.localizedDescription)
                pipeline = nil
                onFailure?(error.localizedDescription)
            }
        }
    }

    func finish() {
        startTask?.cancel()
        startTask = nil
        let pipeline = pipeline
        let target = targetApp
        self.pipeline = nil
        targetApp = nil
        state = .idle

        Task {
            await pipeline?.stop()
            let raw = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
            liveText = ""
            guard !raw.isEmpty else {
                onFinish?("", false)
                return
            }

            let text = await TextPolish.run(SpokenCommands.apply(expand(raw)), options: polish, localeIdentifier: localeIdentifier)
            history.insert(Dictation(text: text), at: 0)
            guard AXIsProcessTrusted(), target != nil else {
                onFinish?(text, true)
                return
            }
            await Self.paste(text, into: target)
            onFinish?(text, false)
        }
    }

    private static func paste(_ text: String, into target: NSRunningApplication?) async {
        guard !text.isEmpty else { return }
        if let target, !target.isActive {
            target.activate()
            try? await Task.sleep(for: .milliseconds(180))
        }
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cgAnnotatedSessionEventTap)
        }

        guard let previous else { return }
        try? await Task.sleep(for: .milliseconds(400))
        pasteboard.clearContents()
        pasteboard.setString(previous, forType: .string)
    }
}
