import SwiftUI

struct NotetakerShell: View {
    let model: MeetingSession

    @State private var selection: NavSection = .dictation
    private let settings = AppSettings.shared
    @State private var island = IslandController()
    @State private var hotkey = GlobalHotkey()
    @State private var gesture = DictationGesture()
    @State private var dictation = DictationSession()
    @State private var files = FileTranscriptionModel()
    @State private var snippets = SnippetStore()
    @State private var isSidebarCollapsed = false
    @State private var meetings: [Meeting] = []
    @State private var meetingStartedAt: Date?
    @State private var elapsed: TimeInterval = 0
    @State private var meetingDetector = MeetingDetector()
    @State private var isDetectedMeeting = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(selection: $selection, isCollapsed: $isSidebarCollapsed)
            HStack(alignment: .top, spacing: 0) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                if selection == .notetaker, !meetings.isEmpty, !model.phase.isRunning {
                    StatsRailView(meetings: meetings)
                        .padding(.top, 30)
                        .padding(.trailing, 30)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .cardSurface(Theme.canvas)
            .padding([.vertical, .trailing], Theme.contentInset)
        }
        .id(settings.localeIdentifier)
        .frame(minWidth: 1_060, minHeight: 700)
        .background(Theme.sidebarBackground)
        .onAppear {
            registerHotkey()
            gesture.onStart = startDictation
            gesture.onFinish = finishDictation
            dictation.onFinish = dictationFinished
            dictation.onFailure = { message in
                island.isSessionActive = false
                island.isProcessing = false
                island.flashWarning(String(message.prefix(28)))
                feedback(.warning)
            }
            island.onActivate = toggleDictation
            island.staysVisible = islandStaysVisible
            island.onRecordMeeting = startDetectedMeeting
            island.onDismissMeeting = { island.dismissMeetingPrompt() }
            meetingDetector.onCallStarted = callStarted
            meetingDetector.onCallEnded = callEnded
            applyMeetingDetection(settings.meetingDetection)
        }
        .onChange(of: settings.meetingDetection) { _, mode in applyMeetingDetection(mode) }
        .onChange(of: islandStaysVisible) { _, stays in island.staysVisible = stays }
        .onChange(of: settings.hotkey) { _, _ in registerHotkey() }
        .onChange(of: HotkeyCapture.shared.isCapturing) { _, isCapturing in
            isCapturing ? hotkey.unregister() : registerHotkey()
        }
        .onChange(of: model.phase) { _, phase in
            guard case .failed = phase else { return }
            island.isSessionActive = false
            island.hide()
            meetingStartedAt = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .speechMDToggleDictation)) { _ in toggleDictation() }
        .task(id: meetingStartedAt) {
            guard let startedAt = meetingStartedAt else { return }
            while !Task.isCancelled {
                elapsed = Date().timeIntervalSince(startedAt)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch selection {
        case .dictation:
            DictationView(session: dictation, hotkey: settings.hotkey, onToggle: toggleDictation)
        case .notetaker:
            MeetingFeedView(
                days: MeetingDay.group(meetings),
                model: model,
                elapsed: elapsed,
                capturesSystemAudio: settings.captureSystemAudio,
                onToggleMeeting: toggleMeeting,
                onUseMicrophoneOnly: {
                    settings.captureSystemAudio = false
                    toggleMeeting()
                }
            )
        case .files:
            FileTranscriptionView(
                model: files,
                onChooseFile: { files.chooseFile(localeIdentifier: settings.localeIdentifier, mode: settings.recognitionMode) },
                onDrop: { files.transcribe(url: $0, localeIdentifier: settings.localeIdentifier, mode: settings.recognitionMode) }
            )
        case .dictionary:
            SnippetsView(store: snippets)
        }
    }

    private var islandStaysVisible: Bool { settings.showIsland && settings.islandAlwaysVisible }

    private func dictationFinished(text: String, needsCopy: Bool) {
        island.isProcessing = false
        if !text.isEmpty {
            snippets.recordDictation(text)
            if !needsCopy {
                Task {
                    await CorrectionWatcher.watch(pasted: text) { snippets.recordCorrection(wrong: $0, right: $1) }
                }
            }
        }
        if needsCopy {
            island.showResult(text)
            feedback(.warning)
        } else {
            island.hide()
            if !text.isEmpty { feedback(.finish) }
        }
    }

    private func registerHotkey() {
        if settings.hotkey.isFunctionKey { GlobeKeyAction.disable() }
        guard !HotkeyCapture.shared.isCapturing else { return }
        hotkey.register(
            settings.hotkey,
            onPress: { if !model.phase.isRunning { gesture.keyDown() } },
            onRelease: { gesture.keyUp() }
        )
    }

    private func toggleDictation() {
        guard !model.phase.isRunning else { return }
        gesture.reset()
        dictation.isRunning ? finishDictation() : startDictation()
    }

    private func startDictation() {
        dictation.start(
            localeIdentifier: settings.localeIdentifier,
            mode: settings.recognitionMode,
            inputDeviceUID: settings.inputDeviceUID,
            contextualTerms: SpokenTerms.all(with: snippets.snippets.map(\.expansion)),
            polish: PolishOptions(terms: settings.polishTerms, soften: settings.softenLanguage, markdown: settings.formatAsMarkdown),
            expand: { snippets.expand($0) }
        )
        island.isSessionActive = true
        island.isVisible = settings.showIsland
        feedback(.start)
    }

    private func finishDictation() {
        dictation.finish()
        island.isSessionActive = false
        island.warning = nil
        island.isProcessing = true
    }

    private func feedback(_ kind: Feedback) {
        kind.play(sound: settings.soundFeedback, haptic: settings.hapticFeedback)
    }

    private func toggleMeeting() {
        guard !model.phase.isRunning else { return finishMeeting() }
        model.start(
            localeIdentifier: settings.localeIdentifier,
            mode: settings.recognitionMode,
            inputDeviceUID: settings.inputDeviceUID,
            systemAudio: settings.captureSystemAudio
        )
        meetingStartedAt = Date()
        elapsed = 0
        isDetectedMeeting = false
        island.isSessionActive = true
        island.isVisible = settings.showIsland
    }

    private func finishMeeting() {
        let startedAt = meetingStartedAt ?? Date()
        model.stop()
        let you = model.you.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let others = model.others.text.trimmingCharacters(in: .whitespacesAndNewlines)
        island.isSessionActive = false
        island.hide()
        meetingStartedAt = nil
        elapsed = 0
        guard !you.isEmpty || !others.isEmpty else { return }
        meetings.insert(Meeting(startedAt: startedAt, duration: Date().timeIntervalSince(startedAt), you: you, others: others), at: 0)
    }

    private func applyMeetingDetection(_ mode: MeetingDetectionMode) {
        guard mode != .off else {
            meetingDetector.stop()
            island.dismissMeetingPrompt()
            return
        }
        meetingDetector.start()
    }

    private func callStarted(_ call: DetectedCall) {
        guard !model.phase.isRunning, !dictation.isRunning else { return }
        switch settings.meetingDetection {
        case .off: break
        case .notify: island.showMeetingPrompt(call)
        case .autoRecord: startDetectedMeeting()
        }
    }

    private func callEnded() {
        island.dismissMeetingPrompt()
        guard isDetectedMeeting, model.phase.isRunning else { return }
        finishMeeting()
        isDetectedMeeting = false
    }

    private func startDetectedMeeting() {
        island.meetingPrompt = nil
        guard !model.phase.isRunning, !dictation.isRunning else { return }
        toggleMeeting()
        isDetectedMeeting = true
    }
}
