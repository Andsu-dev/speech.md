import SwiftUI

/// Layout raiz: sidebar · conteúdo · coluna de stats.
struct NotetakerShell: View {
    let model: MeetingSession

    @State private var selection: NavSection = .dictation
    @State private var settings = AppSettings()
    @State private var island = IslandController()
    @State private var hotkey = GlobalHotkey(id: 1)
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
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if selection == .notetaker, !meetings.isEmpty, !model.phase.isRunning {
                    StatsRailView(stats: UsageStats(meetings: meetings))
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
            registerHotkeys()
            gesture.onStart = startDictation
            gesture.onFinish = finishDictation
            dictation.onFinish = handleDictationOutcome
            dictation.onFailure = handleDictationFailure
            // Parada na borda ela é o botão de começar a falar sem passar
            // pelo app.
            island.onActivate = toggleDictation
            island.staysVisible = islandStaysVisible
            island.onRecordMeeting = startDetectedMeeting
            island.onDismissMeeting = { island.dismissMeetingPrompt() }
            meetingDetector.onCallStarted = handleCallStarted
            meetingDetector.onCallEnded = handleCallEnded
            applyMeetingDetection(settings.meetingDetection)
        }
        .onChange(of: settings.meetingDetection) { _, mode in applyMeetingDetection(mode) }
        .onChange(of: islandStaysVisible) { _, stays in island.staysVisible = stays }
        .onChange(of: settings.hotkey) { _, _ in registerHotkeys() }
        .onChange(of: HotkeyCapture.shared.isCapturing) { _, isCapturing in
            isCapturing ? hotkey.unregister() : registerHotkeys()
        }
        .onChange(of: model.phase) { _, phase in
            guard case .failed = phase else { return }
            island.isSessionActive = false
            island.hide()
            meetingStartedAt = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .speechMDNavigate)) { note in
            if let target = note.object as? NavSection {
                selection = target
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .speechMDToggleDictation)) { _ in
            toggleDictation()
        }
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
            DictationView(
                session: dictation,
                hotkey: settings.hotkey,
                onToggle: toggleDictation
            )
        case .notetaker:
            MeetingFeedView(
                days: MeetingDay.group(meetings),
                model: model,
                elapsed: elapsed,
                capturesSystemAudio: settings.captureSystemAudio,
                onStartMeeting: toggleMeeting,
                onUseMicrophoneOnly: {
                    settings.captureSystemAudio = false
                    toggleMeeting()
                }
            )
        case .files:
            FileTranscriptionView(
                model: files,
                onChooseFile: {
                    files.chooseFile(
                        localeIdentifier: settings.localeIdentifier,
                        mode: settings.recognitionMode
                    )
                },
                onDrop: { url in
                    files.transcribe(
                        url: url,
                        localeIdentifier: settings.localeIdentifier,
                        mode: settings.recognitionMode
                    )
                }
            )
        case .dictionary:
            SnippetsView(store: snippets)
        case .settings:
            SettingsView(settings: settings)
        }
    }

    private func handleDictationFailure(_ message: String) {
        island.isSessionActive = false
        island.isProcessing = false
        island.flashWarning(String(message.prefix(28)))
        playFeedback(.warning)
    }

    private func handleDictationOutcome(_ outcome: DictationOutcome) {
        island.isProcessing = false
        if !outcome.text.isEmpty {
            snippets.recordDictation(outcome.text)
            if !outcome.needsCopy {
                Task {
                    await CorrectionWatcher.watch(pasted: outcome.text) { wrong, right in
                        snippets.recordCorrection(wrong: wrong, right: right)
                    }
                }
            }
        }
        if outcome.needsCopy {
            island.showResult(outcome.text)
            playFeedback(.warning)
        } else {
            island.hide()
            if !outcome.text.isEmpty {
                playFeedback(.finish)
            }
        }
    }

    private func registerHotkeys() {
        if settings.hotkey.isFunctionKey { GlobeKeyAction.disableIfNeeded() }

        guard !HotkeyCapture.shared.isCapturing else { return }

        hotkey.register(
            settings.hotkey,
            onPress: { guard !model.phase.isRunning else { return }; gesture.keyDown() },
            onRelease: { gesture.keyUp() }
        )
    }

    /// O botão Falar e o clique na ilha entram por aqui; o gesto precisa saber
    /// para não achar que ainda está gravando no próximo toque da tecla.
    /// A ilha só fica parada na tela se ela estiver ligada e a opção também.
    private var islandStaysVisible: Bool {
        settings.showIsland && settings.islandAlwaysVisible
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
            formatAsMarkdown: settings.formatAsMarkdown,
            polishTerms: settings.polishTerms,
            softenLanguage: settings.softenLanguage,
            expand: { snippets.expand($0) }
        )
        island.isSessionActive = true
        island.isVisible = settings.showIsland
        playFeedback(.start)
    }

    private func finishDictation() {
        dictation.finish()
        island.isSessionActive = false
        island.warning = nil
        island.isProcessing = true
    }

    private func playFeedback(_ kind: Feedback.Kind) {
        Feedback.play(
            kind,
            sound: settings.soundFeedback,
            haptic: settings.hapticFeedback
        )
    }

    private func toggleMeeting() {
        if model.phase.isRunning {
            finishMeeting()
        } else {
            model.localeIdentifier = settings.localeIdentifier
            model.recognitionMode = settings.recognitionMode
            model.inputDeviceUID = settings.inputDeviceUID
            if settings.captureSystemAudio {
                model.startCall()
            } else {
                model.startMicrophone()
            }
            meetingStartedAt = Date()
            elapsed = 0
            isDetectedMeeting = false
            island.isSessionActive = true
            island.isVisible = settings.showIsland
        }
    }

    private func applyMeetingDetection(_ mode: MeetingDetectionMode) {
        if mode == .off {
            meetingDetector.stop()
            island.dismissMeetingPrompt()
        } else {
            meetingDetector.start()
        }
    }

    private func handleCallStarted(_ call: DetectedCall) {
        guard !model.phase.isRunning, !dictation.isRunning else { return }
        switch settings.meetingDetection {
        case .off: break
        case .notify: island.showMeetingPrompt(call)
        case .autoRecord: startDetectedMeeting()
        }
    }

    private func handleCallEnded() {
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

    private func finishMeeting() {
        let startedAt = meetingStartedAt ?? Date()
        let duration = Date().timeIntervalSince(startedAt)
        let you = model.youTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let others = model.othersTranscript.trimmingCharacters(in: .whitespacesAndNewlines)

        model.stop()
        island.isSessionActive = false
        island.hide()
        meetingStartedAt = nil
        elapsed = 0
        guard !you.isEmpty || !others.isEmpty else { return }

        let excerpt = [you, others].first { !$0.isEmpty } ?? ""
        meetings.insert(
            Meeting(
                title: t(
                    "Reunião de \(Meeting.titleFormatter.string(from: startedAt))",
                    "Meeting at \(Meeting.titleFormatter.string(from: startedAt))"
                ),
                startedAt: startedAt,
                duration: duration,
                participants: others.isEmpty ? 1 : 2,
                excerpt: excerpt,
                wordCount: (you + " " + others).split(separator: " ").count
            ),
            at: 0
        )
    }
}
