import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class FileTranscriptionModel {
    enum State: Equatable {
        case idle, transcribing(String), done(String), failed(String)
    }

    var state: State = .idle
    var transcript = ""
    var realtimeFactor: Double?
    var isBusy: Bool {
        if case .transcribing = state { return true }
        return false
    }

    private var task: Task<Void, Never>?

    func chooseFile(localeIdentifier: String, mode: RecognitionMode) {
        let panel = NSOpenPanel()
        panel.title = "Escolha um áudio para transcrever"
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav, .aiff]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        transcribe(url: url, localeIdentifier: localeIdentifier, mode: mode)
    }

    func transcribe(url: URL, localeIdentifier: String, mode: RecognitionMode) {
        task?.cancel()
        transcript = ""
        realtimeFactor = nil
        state = .transcribing(url.lastPathComponent)
        task = Task(priority: .userInitiated) {
            do {
                let pipeline = SpeechPipeline(localeIdentifier: localeIdentifier, mode: mode)
                let factor = try await pipeline.transcribeFile(at: url) { event in self.transcript = event.text }
                guard !Task.isCancelled else { return }
                realtimeFactor = factor
                state = .done(url.lastPathComponent)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func save(suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(suggestedName).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? transcript.write(to: url, atomically: true, encoding: .utf8)
    }
}
