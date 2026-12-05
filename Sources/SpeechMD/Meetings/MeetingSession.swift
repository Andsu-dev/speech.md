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

    func start(localeIdentifier: String, mode: RecognitionMode, inputDeviceUID: String, systemAudio: Bool) {
        stop()
        phase = .preparing
        you = Channel()
        others = Channel()

        runTask = Task(priority: .userInitiated) {
            do {
                let mic = SpeechPipeline(localeIdentifier: localeIdentifier, mode: mode, inputDeviceUID: inputDeviceUID.isEmpty ? nil : inputDeviceUID)
                pipelines = [mic]
                try await mic.startMicrophone { self.you = Channel(text: $0.text, lagMilliseconds: $0.lagMilliseconds) }

                if systemAudio {
                    guard let format = SystemAudioCapture.format else { throw SpeechPipelineError.unavailable }
                    let system = SpeechPipeline(localeIdentifier: localeIdentifier, mode: mode)
                    pipelines.append(system)
                    try await system.startAudioStream(sourceFormat: format) {
                        self.others = Channel(text: $0.text, lagMilliseconds: $0.lagMilliseconds)
                    }
                    let capture = SystemAudioCapture { input in
                        Task(priority: .high) { await system.appendAudio(input.buffer) }
                    }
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
        let pipelines = pipelines
        let capture = capture
        self.pipelines = []
        self.capture = nil
        Task {
            await capture?.stop()
            for pipeline in pipelines { await pipeline.stop() }
        }
        if phase.isRunning { phase = .idle }
    }
}
