import AVFoundation
import Accelerate
import AudioToolbox
import CoreMedia
import Foundation
import Speech
import Synchronization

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
    private let isMeeting: Bool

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
        contextualTerms: [String] = SpokenTerms.all(),
        isMeeting: Bool = false
    ) {
        locale = Locale(identifier: localeIdentifier)
        self.mode = mode
        self.inputDeviceUID = inputDeviceUID
        self.contextualTerms = contextualTerms
        self.isMeeting = isMeeting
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

        let feed = try await start(sourceFormat: format, gated: true, onEvent: onEvent)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            feed.receive(buffer)
        }
        self.engine = engine
        engine.prepare()
        try engine.start()
        startedAt = .now
    }

    func startAudioStream(sourceFormat: AVAudioFormat, onEvent: @escaping EventHandler) async throws {
        try await start(sourceFormat: sourceFormat, gated: true, onEvent: onEvent)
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
        let feed = try await start(sourceFormat: format, gated: false, onEvent: onEvent)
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
    private func start(sourceFormat: AVAudioFormat, gated: Bool, onEvent: @escaping EventHandler) async throws -> AudioFeed {
        let module: any SpeechModule
        let consume: @Sendable () async throws -> Void
        switch mode {
        case .lowLatency:
            guard let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
                throw SpeechPipelineError.unsupportedLocale(locale.identifier)
            }
            var preset: DictationTranscriber.Preset = isMeeting ? .longDictation : .progressiveShortDictation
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
            let transcriber = SpeechTranscriber(locale: supported, preset: isMeeting ? .transcription : .progressiveTranscription)
            module = transcriber
            consume = { [weak self] in
                for try await result in transcriber.results {
                    await self?.receive(String(result.text.characters), isFinal: result.isFinal, audioEnd: result.range.end.seconds, onEvent: onEvent)
                }
            }
        }

        try await ensureAssets(for: module, key: "\(mode.rawValue)-\(locale.identifier)")
        let priority: TaskPriority = isMeeting ? .utility : .high
        let analyzer = SpeechAnalyzer(modules: [module], options: SpeechAnalyzer.Options(priority: priority, modelRetention: .lingering))
        let context = AnalysisContext()
        context.contextualStrings = [.general: contextualTerms]
        try await analyzer.setContext(context)
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: sourceFormat) else {
            throw SpeechPipelineError.unavailable
        }

        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let feed = try AudioFeed(
            from: sourceFormat,
            to: analyzerFormat,
            continuation: continuation,
            onGateClosed: gated ? silenceHandler() : nil
        )
        self.analyzer = analyzer
        self.feed = feed
        finalized = []
        volatile = ""
        resultTask = Task(priority: priority) { _ = try? await consume() }
        try await analyzer.prepareToAnalyze(in: analyzerFormat)
        try await analyzer.start(inputSequence: stream)
        startedAt = .now
        return feed
    }

    private static let verifiedAssets = Mutex<Set<String>>([])

    private func ensureAssets(for module: any SpeechModule, key: String) async throws {
        guard !Self.verifiedAssets.withLock({ $0.contains(key) }) else { return }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
        Self.verifiedAssets.withLock { _ = $0.insert(key) }
    }

    private func silenceHandler() -> @Sendable (CMTime) -> Void {
        { [weak self] time in
            Task(priority: .utility) { await self?.finalize(through: time) }
        }
    }

    private func finalize(through time: CMTime) async {
        try? await analyzer?.finalize(through: time)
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
    private let onGateClosed: (@Sendable (CMTime) -> Void)?
    private let lock = NSLock()
    private var framePosition: Int64 = 0
    private var yieldedEnd: Int64 = 0
    private var silentSeconds: Double = 0
    private var isGateOpen = false
    private var preroll: AVAudioPCMBuffer?
    private var spare: AVAudioPCMBuffer?

    private static let speechThreshold: Float = 0.003
    private static let hangoverSeconds: Double = 0.8

    init(
        from source: AVAudioFormat,
        to format: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        onGateClosed: (@Sendable (CMTime) -> Void)?
    ) throws {
        guard let converter = AVAudioConverter(from: source, to: format) else { throw SpeechPipelineError.unavailable }
        self.converter = converter
        self.format = format
        self.continuation = continuation
        self.onGateClosed = onGateClosed
    }

    @discardableResult
    func receive(_ source: AVAudioPCMBuffer) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let onGateClosed else { return convert(source, from: nil) }

        if Self.rms(of: source) >= Self.speechThreshold {
            if !isGateOpen {
                converter.reset()
                isGateOpen = true
                if let preroll {
                    convert(preroll, from: framePosition - frames(of: preroll))
                    self.preroll = nil
                }
            }
            silentSeconds = 0
            return convert(source, from: framePosition)
        }

        if isGateOpen {
            silentSeconds += Double(source.frameLength) / source.format.sampleRate
            if silentSeconds <= Self.hangoverSeconds {
                return convert(source, from: framePosition)
            }
            isGateOpen = false
            onGateClosed(time(framePosition))
        }
        keepAsPreroll(source)
        framePosition += frames(of: source)
        return true
    }

    func finish() {
        continuation.finish()
    }

    @discardableResult
    private func convert(_ source: AVAudioPCMBuffer, from position: Int64?) -> Bool {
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
        guard let position else {
            continuation.yield(AnalyzerInput(buffer: output))
            return true
        }
        let start = max(position, yieldedEnd)
        yieldedEnd = start + Int64(output.frameLength)
        framePosition = max(framePosition, yieldedEnd)
        continuation.yield(AnalyzerInput(buffer: output, bufferStartTime: time(start)))
        return true
    }

    private func keepAsPreroll(_ source: AVAudioPCMBuffer) {
        if spare?.format != source.format || (spare?.frameCapacity ?? 0) < source.frameLength {
            spare = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength)
        }
        guard let spare, let from = source.floatChannelData, let to = spare.floatChannelData else { return }
        let planes = source.format.isInterleaved ? 1 : Int(source.format.channelCount)
        for plane in 0..<planes {
            to[plane].update(from: from[plane], count: Int(source.frameLength) * source.stride)
        }
        spare.frameLength = source.frameLength
        preroll = spare
    }

    private func frames(of buffer: AVAudioPCMBuffer) -> Int64 {
        Int64((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded())
    }

    private func time(_ frame: Int64) -> CMTime {
        CMTime(value: frame, timescale: CMTimeScale(format.sampleRate))
    }

    private static func rms(of buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
            return .greatestFiniteMagnitude
        }
        var value: Float = 0
        vDSP_rmsqv(channel, buffer.stride, &value, vDSP_Length(buffer.frameLength))
        return value
    }
}

private final class ConverterInput: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    var wasSupplied = false

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }
}
