import AVFoundation
import Foundation
import Observation

/// Grava uma reunião em dois canais independentes: microfone (você) e áudio do
/// sistema (os outros participantes).
@MainActor
@Observable
final class MeetingSession {
    enum Phase: Equatable {
        case idle
        case preparing
        case listening
        case calling
        case failed(String)

        var isRunning: Bool {
            switch self {
            case .preparing, .listening, .calling: true
            case .idle, .failed: false
            }
        }
    }

    var phase: Phase = .idle
    var youTranscript = ""
    var othersTranscript = ""
    var youMetrics = RunMetrics.empty
    var othersMetrics = RunMetrics.empty
    var localeIdentifier = "pt-BR"
    var recognitionMode: RecognitionMode = .lowLatency
    var inputDeviceUID = ""

    private var youPipeline: SpeechPipeline?
    private var othersPipeline: SpeechPipeline?
    private var systemAudioCapture: SystemAudioCapture?
    private var runTask: Task<Void, Never>?
    @ObservationIgnored private var systemAudioTask: Task<Void, Never>?
    @ObservationIgnored private var pendingYou: TranscriptEvent?
    @ObservationIgnored private var pendingOthers: TranscriptEvent?
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    /// Microfone e áudio do sistema, cada um no seu analyzer — um SpeechAnalyzer
    /// processa uma sequência por vez.
    func startCall() {
        stop()
        phase = .preparing
        reset()

        runTask = Task(priority: .userInitiated) {
            let you = SpeechPipeline(
                localeIdentifier: localeIdentifier,
                mode: recognitionMode,
                inputDeviceUID: inputDeviceUID.isEmpty ? nil : inputDeviceUID,
                isMeeting: true
            )
            let others = SpeechPipeline(localeIdentifier: localeIdentifier, mode: recognitionMode, isMeeting: true)
            youPipeline = you
            othersPipeline = others

            do {
                try await you.startMicrophone { [weak self] event in
                    self?.receive(you: event)
                }

                guard let systemFormat = AVAudioFormat(
                    standardFormatWithSampleRate: SystemAudioCapture.sampleRate,
                    channels: SystemAudioCapture.channelCount
                ) else {
                    throw SystemAudioCaptureError.invalidAudioFormat
                }

                try await others.startAudioStream(sourceFormat: systemFormat) { [weak self] event in
                    self?.receive(others: event)
                }

                let (buffers, bufferSink) = AsyncStream.makeStream(of: CapturedAudioBuffer.self)
                systemAudioTask = Task(priority: .userInitiated) {
                    for await input in buffers {
                        await others.appendAudio(input.buffer)
                    }
                }
                let capture = SystemAudioCapture { input in
                    bufferSink.yield(input)
                }
                systemAudioCapture = capture
                try await capture.start()

                guard !Task.isCancelled else { return }
                phase = .calling
            } catch {
                await tearDown()
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// Só o microfone: dispensa a permissão de gravação de tela.
    func startMicrophone() {
        stop()
        phase = .preparing
        reset()

        runTask = Task(priority: .userInitiated) {
            do {
                let you = SpeechPipeline(
                    localeIdentifier: localeIdentifier,
                    mode: recognitionMode,
                    inputDeviceUID: inputDeviceUID.isEmpty ? nil : inputDeviceUID,
                    isMeeting: true
                )
                youPipeline = you
                try await you.startMicrophone { [weak self] event in
                    self?.receive(you: event)
                }
                guard !Task.isCancelled else { return }
                phase = .listening
            } catch {
                await tearDown()
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func stop() {
        runTask?.cancel()
        runTask = nil
        systemAudioTask?.cancel()
        systemAudioTask = nil
        flush()

        let you = youPipeline
        let others = othersPipeline
        let capture = systemAudioCapture
        youPipeline = nil
        othersPipeline = nil
        systemAudioCapture = nil

        Task {
            await capture?.stop()
            await you?.stop()
            await others?.stop()
            flush()
        }

        if phase.isRunning {
            phase = .idle
        }
    }

    private func tearDown() async {
        systemAudioTask?.cancel()
        systemAudioTask = nil
        await systemAudioCapture?.stop()
        await youPipeline?.stop()
        await othersPipeline?.stop()
        systemAudioCapture = nil
        youPipeline = nil
        othersPipeline = nil
    }

    private func receive(you event: TranscriptEvent) {
        pendingYou = event
        scheduleFlush()
    }

    private func receive(others event: TranscriptEvent) {
        pendingOthers = event
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func flush() {
        flushTask?.cancel()
        flushTask = nil
        if let pendingYou {
            youTranscript = pendingYou.accumulatedText
            youMetrics = pendingYou.metrics
            self.pendingYou = nil
        }
        if let pendingOthers {
            othersTranscript = pendingOthers.accumulatedText
            othersMetrics = pendingOthers.metrics
            self.pendingOthers = nil
        }
    }

    private func reset() {
        flushTask?.cancel()
        flushTask = nil
        pendingYou = nil
        pendingOthers = nil
        youTranscript = ""
        othersTranscript = ""
        youMetrics = .empty
        othersMetrics = .empty
    }
}
