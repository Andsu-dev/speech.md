import AVFoundation
import Observation

@MainActor
@Observable
final class MeetingSession {
    enum Phase: Equatable {
        case idle, preparing, listening, failed(String)

        var isRunning: Bool { self == .preparing || self == .listening }
    }

    struct Channel {
        var text = ""
        var lagMilliseconds: Double?
    }

    var phase: Phase = .idle
    var you = Channel()
    var others = Channel()

    private var pipelines: [SpeechPipeline] = []
    private var capture: SystemAudioCapture?
    private var runTask: Task<Void, Never>?
    @ObservationIgnored private var systemAudioTask: Task<Void, Never>?
    @ObservationIgnored private var pendingYou: Channel?
    @ObservationIgnored private var pendingOthers: Channel?
    @ObservationIgnored private var flushTask: Task<Void, Never>?

    func start(localeIdentifier: String, mode: RecognitionMode, inputDeviceUID: String, systemAudio: Bool) {
        stop()
        phase = .preparing
        you = Channel()
        others = Channel()

        runTask = Task(priority: .userInitiated) {
            do {
                let mic = SpeechPipeline(
                    localeIdentifier: localeIdentifier,
                    mode: mode,
                    inputDeviceUID: inputDeviceUID.isEmpty ? nil : inputDeviceUID,
                    isMeeting: true
                )
                pipelines = [mic]
                try await mic.startMicrophone {
                    self.pendingYou = Channel(text: $0.text, lagMilliseconds: $0.lagMilliseconds)
                    self.scheduleFlush()
                }

                if systemAudio {
                    guard let format = SystemAudioCapture.format else { throw SpeechPipelineError.unavailable }
                    let system = SpeechPipeline(localeIdentifier: localeIdentifier, mode: mode, isMeeting: true)
                    pipelines.append(system)
                    try await system.startAudioStream(sourceFormat: format) {
                        self.pendingOthers = Channel(text: $0.text, lagMilliseconds: $0.lagMilliseconds)
                        self.scheduleFlush()
                    }
                    let (buffers, sink) = AsyncStream.makeStream(of: CapturedAudioBuffer.self)
                    systemAudioTask = Task(priority: .userInitiated) {
                        for await input in buffers {
                            await system.appendAudio(input.buffer)
                        }
                    }
                    let capture = SystemAudioCapture { sink.yield($0) }
                    self.capture = capture
                    try await capture.start()
                }
                guard !Task.isCancelled else { return }
                phase = .listening
            } catch {
                stop()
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
        let pipelines = pipelines
        let capture = capture
        self.pipelines = []
        self.capture = nil
        Task {
            await capture?.stop()
            for pipeline in pipelines { await pipeline.stop() }
            flush()
        }
        if phase.isRunning { phase = .idle }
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
            you = pendingYou
            self.pendingYou = nil
        }
        if let pendingOthers {
            others = pendingOthers
            self.pendingOthers = nil
        }
    }
}
