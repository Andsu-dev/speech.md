import AVFoundation
import AudioToolbox
import CoreMedia
import Foundation
import Speech

enum RecognitionMode: String, CaseIterable, Identifiable, Sendable {
    case lowLatency
    case quality

    var id: Self { self }

    var label: String {
        switch self {
        case .lowLatency: t("Baixa latência", "Low latency")
        case .quality: t("Maior precisão", "Higher accuracy")
        }
    }
}

struct TranscriptEvent: Sendable {
    let text: String
    let lagMilliseconds: Double?
}

enum SpeechPipelineError: LocalizedError {
    case unavailable
    case unsupportedLocale(String)
    case noMicrophone
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .unavailable:
            t("SpeechTranscriber não está disponível neste Mac.", "SpeechTranscriber is not available on this Mac.")
        case .unsupportedLocale(let locale):
            t("O locale \(locale) não é suportado pelo SpeechTranscriber.", "The locale \(locale) is not supported by SpeechTranscriber.")
        case .noMicrophone:
            t("Nenhum microfone foi encontrado.", "No microphone was found.")
        case .noDisplay:
            t("Nenhuma tela disponível para capturar o áudio da call.", "No display available to capture the call audio.")
        }
    }
}

actor SpeechPipeline {
    typealias EventHandler = @MainActor @Sendable (TranscriptEvent) -> Void

    private let locale: Locale
    private let mode: RecognitionMode
    private let inputDeviceUID: String?
    private let contextualTerms: [String]

    private var analyzer: SpeechAnalyzer?
    private var resultTask: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var feed: AudioFeed?
    private var startedAt: ContinuousClock.Instant?
    private var finalized: [String] = []
    private var volatile = ""

    init(
        localeIdentifier: String,
        mode: RecognitionMode,
        inputDeviceUID: String? = nil,
        contextualTerms: [String] = SpokenTerms.all()
    ) {
        locale = Locale(identifier: localeIdentifier)
        self.mode = mode
        self.inputDeviceUID = inputDeviceUID
        self.contextualTerms = contextualTerms
    }

    func startMicrophone(onEvent: @escaping EventHandler) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw SpeechPipelineError.noMicrophone }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        if let inputDeviceUID, let unit = input.audioUnit, var device = AudioInputDevice.coreAudioID(for: inputDeviceUID) {
            AudioUnitSetProperty(
                unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                &device, UInt32(MemoryLayout<AudioDeviceID>.size)
            )
        }
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { throw SpeechPipelineError.noMicrophone }

        let feed = try await start(sourceFormat: format, onEvent: onEvent)
        input.installTap(onBus: 0, bufferSize: 256, format: format) { buffer, _ in
            feed.receive(buffer)
        }
        self.engine = engine
        engine.prepare()
        try engine.start()
        startedAt = .now
    }

    func startAudioStream(sourceFormat: AVAudioFormat, onEvent: @escaping EventHandler) async throws {
        try await start(sourceFormat: sourceFormat, onEvent: onEvent)
        startedAt = nil
    }

    func appendAudio(_ buffer: AVAudioPCMBuffer) {
        if startedAt == nil { startedAt = .now }
        feed?.receive(buffer)
    }

    func transcribeFile(at url: URL, onEvent: @escaping EventHandler) async throws -> Double {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let duration = Double(file.length) / format.sampleRate
        let feed = try await start(sourceFormat: format, onEvent: onEvent)
        let begin = ContinuousClock.now
        while file.framePosition < file.length,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192),
              (try? file.read(into: buffer)) != nil,
              buffer.frameLength > 0,
              feed.receive(buffer) {
            await Task.yield()
        }
        feed.finish()
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        let elapsed = begin.duration(to: .now) / .seconds(1)
        await resultTask?.value
        return elapsed > 0 ? duration / elapsed : 0
    }

    func stop() async {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        feed?.finish()
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            await analyzer?.cancelAndFinishNow()
        }
        await resultTask?.value
        resultTask = nil
        feed = nil
        engine = nil
        analyzer = nil
    }

    @discardableResult
    private func start(sourceFormat: AVAudioFormat, onEvent: @escaping EventHandler) async throws -> AudioFeed {
        let module: any SpeechModule
        let consume: @Sendable () async throws -> Void
        switch mode {
        case .lowLatency:
            guard let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
                throw SpeechPipelineError.unsupportedLocale(locale.identifier)
            }
            var preset = DictationTranscriber.Preset.progressiveShortDictation
            preset.transcriptionOptions.insert(.punctuation)
            let transcriber = DictationTranscriber(locale: supported, preset: preset)
            module = transcriber
            consume = { [weak self] in
                for try await result in transcriber.results {
                    await self?.receive(String(result.text.characters), isFinal: result.isFinal, audioEnd: result.range.end.seconds, onEvent: onEvent)
                }
            }
        case .quality:
            guard SpeechTranscriber.isAvailable else { throw SpeechPipelineError.unavailable }
            guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
                throw SpeechPipelineError.unsupportedLocale(locale.identifier)
            }
            let transcriber = SpeechTranscriber(locale: supported, preset: .progressiveTranscription)
            module = transcriber
            consume = { [weak self] in
                for try await result in transcriber.results {
                    await self?.receive(String(result.text.characters), isFinal: result.isFinal, audioEnd: result.range.end.seconds, onEvent: onEvent)
                }
            }
        }

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [module], options: SpeechAnalyzer.Options(priority: .high, modelRetention: .lingering))
        let context = AnalysisContext()
        context.contextualStrings = [.general: contextualTerms]
        try await analyzer.setContext(context)
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: sourceFormat) else {
            throw SpeechPipelineError.unavailable
        }

        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let feed = try AudioFeed(from: sourceFormat, to: analyzerFormat, continuation: continuation)
        self.analyzer = analyzer
        self.feed = feed
        finalized = []
        volatile = ""
        resultTask = Task(priority: .high) { _ = try? await consume() }
        try await analyzer.prepareToAnalyze(in: analyzerFormat)
        try await analyzer.start(inputSequence: stream)
        startedAt = .now
        return feed
    }

    private func receive(_ raw: String, isFinal: Bool, audioEnd: Double, onEvent: EventHandler) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if isFinal {
            finalized.append(text)
            volatile = ""
        } else {
            volatile = text
        }
        let lag = audioEnd.isFinite ? startedAt.map { max(0, $0.duration(to: .now) / .seconds(1) - audioEnd) * 1_000 } : nil
        let combined = (finalized + [volatile]).filter { !$0.isEmpty }.joined(separator: " ")
        await onEvent(TranscriptEvent(text: combined, lagMilliseconds: lag))
    }
}

private final class AudioFeed: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()

    init(from source: AVAudioFormat, to format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) throws {
        guard let converter = AVAudioConverter(from: source, to: format) else { throw SpeechPipelineError.unavailable }
        self.converter = converter
        self.format = format
        self.continuation = continuation
    }

    @discardableResult
    func receive(_ source: AVAudioPCMBuffer) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let capacity = AVAudioFrameCount(ceil(Double(source.frameLength) * format.sampleRate / source.format.sampleRate)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return false }
        let input = ConverterInput(source)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outputStatus in
            if input.wasSupplied {
                outputStatus.pointee = .noDataNow
                return nil
            }
            input.wasSupplied = true
            outputStatus.pointee = .haveData
            return input.buffer
        }
        guard error == nil, status == .haveData || status == .inputRanDry, output.frameLength > 0 else { return false }
        continuation.yield(AnalyzerInput(buffer: output))
        return true
    }

    func finish() {
        continuation.finish()
    }
}

private final class ConverterInput: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    var wasSupplied = false

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }
}
