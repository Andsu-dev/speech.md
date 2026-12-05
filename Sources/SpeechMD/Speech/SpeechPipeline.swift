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

struct RunMetrics: Sendable {
    var firstPartialMilliseconds: Double?
    var latestPipelineLagMilliseconds: Double?
    var partialCount: Int
    var finalCount: Int

    static let empty = RunMetrics(
        firstPartialMilliseconds: nil,
        latestPipelineLagMilliseconds: nil,
        partialCount: 0,
        finalCount: 0
    )
}

struct TranscriptEvent: Sendable {
    let accumulatedText: String
    let metrics: RunMetrics
}

struct BenchmarkResult: Sendable {
    let audioDurationSeconds: Double
    let processingSeconds: Double

    var realtimeFactor: Double {
        guard processingSeconds > 0 else { return 0 }
        return audioDurationSeconds / processingSeconds
    }
}

enum SpeechPipelineError: LocalizedError {
    case unavailable
    case unsupportedLocale(String)
    case noMicrophone

    var errorDescription: String? {
        switch self {
        case .unavailable:
            t("SpeechTranscriber não está disponível neste Mac.", "SpeechTranscriber is not available on this Mac.")
        case .unsupportedLocale(let locale):
            t("O locale \(locale) não é suportado pelo SpeechTranscriber.", "The locale \(locale) is not supported by SpeechTranscriber.")
        case .noMicrophone:
            t("Nenhum microfone foi encontrado.", "No microphone was found.")
        }
    }
}

actor SpeechPipeline {
    typealias EventHandler = @MainActor @Sendable (TranscriptEvent) -> Void

    private let requestedLocale: Locale
    private let mode: RecognitionMode
    private let inputDeviceUID: String?
    private let contextualTerms: [String]
    /// Blocos de leitura de arquivo. Grande o bastante para o custo por bloco
    /// sumir, pequeno o bastante para o analyzer começar enquanto o resto do
    /// arquivo ainda está sendo lido.
    private static let fileReadChunk: AVAudioFrameCount = 8192

    private let isMeeting: Bool
    private var analyzer: SpeechAnalyzer?
    private var resultTask: Task<Void, Never>?
    private var audioEngine: AVAudioEngine?
    private var audioBridge: AudioInputBridge?
    private var startedAt: ContinuousClock.Instant?
    private var metrics = RunMetrics.empty
    private var finalizedSegments: [String] = []
    private var volatileSegment = ""
    private var resetClockOnNextAudio = false

    init(
        localeIdentifier: String,
        mode: RecognitionMode,
        inputDeviceUID: String? = nil,
        contextualTerms: [String] = SpokenTerms.all(),
        isMeeting: Bool = false
    ) {
        requestedLocale = Locale(identifier: localeIdentifier)
        self.mode = mode
        self.inputDeviceUID = inputDeviceUID
        self.contextualTerms = contextualTerms
        self.isMeeting = isMeeting
    }

    /// Pista de vocabulário para o reconhecedor: os estrangeirismos saem
    /// escritos certo já na transcrição, sem custar nada depois.
    private func analysisContext() -> AnalysisContext {
        let context = AnalysisContext()
        context.contextualStrings = [.general: contextualTerms]
        return context
    }

    /// Aponta o engine para o microfone escolhido nos ajustes. Sem escolha, ou
    /// com o dispositivo desconectado, fica o padrão do sistema.
    private func selectInputDevice(on input: AVAudioInputNode) {
        guard let inputDeviceUID,
              let audioUnit = input.audioUnit,
              var deviceID = AudioInputDevice.coreAudioID(for: inputDeviceUID)
        else { return }

        AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
    }

    func startMicrophone(onEvent: @escaping EventHandler) async throws {
        let prepared = try await preparePipeline()
        let analyzer = prepared.analyzer
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw SpeechPipelineError.noMicrophone
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Antes de ler o formato: trocar o dispositivo depois disso deixaria o
        // tap com a taxa de amostragem do microfone antigo.
        selectInputDevice(on: input)
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.channelCount > 0 else {
            throw SpeechPipelineError.noMicrophone
        }
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: prepared.modules,
            considering: inputFormat
        ) else {
            throw SpeechPipelineError.unavailable
        }

        let (inputSequence, inputBuilder) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let bridge = try AudioInputBridge(
            sourceFormat: inputFormat,
            analyzerFormat: analyzerFormat,
            continuation: inputBuilder,
            onGateClosed: silenceHandler()
        )
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { buffer, _ in
            bridge.receive(buffer)
        }

        self.analyzer = analyzer
        audioEngine = engine
        audioBridge = bridge
        startConsumingResults(from: prepared, onEvent: onEvent)

        try await analyzer.prepareToAnalyze(in: analyzerFormat)
        try await analyzer.start(inputSequence: inputSequence)
        engine.prepare()
        try engine.start()
        // SpeechAnalyzer time-codes begin with the audio stream, not when model
        // preparation starts. Anchor the wall clock only after capture is live.
        resetRunState()
    }

    func startAudioStream(
        sourceFormat: AVAudioFormat,
        onEvent: @escaping EventHandler
    ) async throws {
        let prepared = try await preparePipeline()
        let analyzer = prepared.analyzer
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: prepared.modules,
            considering: sourceFormat
        ) else {
            throw SpeechPipelineError.unavailable
        }

        let (inputSequence, inputBuilder) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let bridge = try AudioInputBridge(
            sourceFormat: sourceFormat,
            analyzerFormat: analyzerFormat,
            continuation: inputBuilder,
            onGateClosed: silenceHandler()
        )

        self.analyzer = analyzer
        audioBridge = bridge
        startConsumingResults(from: prepared, onEvent: onEvent)
        try await analyzer.prepareToAnalyze(in: analyzerFormat)
        try await analyzer.start(inputSequence: inputSequence)
        resetClockOnNextAudio = true
        resetRunState()
    }

    func appendAudio(_ buffer: AVAudioPCMBuffer) {
        if resetClockOnNextAudio {
            resetRunState()
            resetClockOnNextAudio = false
        }
        audioBridge?.receive(buffer)
    }

    func benchmarkFile(
        at url: URL,
        onEvent: @escaping EventHandler
    ) async throws -> BenchmarkResult {
        let file = try AVAudioFile(forReading: url)
        let fileFormat = file.processingFormat
        let duration = Double(file.length) / fileFormat.sampleRate
        let prepared = try await preparePipeline()
        let analyzer = prepared.analyzer

        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: prepared.modules,
            considering: fileFormat
        ), let converter = AVAudioConverter(from: fileFormat, to: analyzerFormat) else {
            throw SpeechPipelineError.unavailable
        }

        let (inputSequence, inputBuilder) = AsyncStream.makeStream(of: AnalyzerInput.self)

        self.analyzer = analyzer
        startConsumingResults(from: prepared, onEvent: onEvent)
        try await analyzer.prepareToAnalyze(in: analyzerFormat)

        let clock = ContinuousClock()
        let start = clock.now
        resetRunState(at: start)
        try await analyzer.start(inputSequence: inputSequence)
        await feed(file, through: converter, as: analyzerFormat, into: inputBuilder)
        inputBuilder.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let elapsed = start.duration(to: clock.now).seconds
        await resultTask?.value

        return BenchmarkResult(
            audioDurationSeconds: duration,
            processingSeconds: elapsed
        )
    }

    /// Lê o arquivo em blocos e entrega ao analyzer, tratando erro de leitura
    /// como fim do áudio em vez de deixá-lo derrubar a transcrição inteira.
    ///
    /// O Opus que o WhatsApp grava declara no último page um granule position
    /// maior do que os pacotes contêm: `AVAudioFile.length` promete alguns
    /// frames a mais do que o decodificador entrega, e o `read` final estoura.
    /// `ExtAudioFile` tolera a mesma cauda — o arquivo toca em qualquer player —
    /// e 40 ms tortos no fim não podem custar os 100 s já transcritos.
    private func feed(
        _ file: AVAudioFile,
        through converter: AVAudioConverter,
        as analyzerFormat: AVAudioFormat,
        into continuation: AsyncStream<AnalyzerInput>.Continuation
    ) async {
        let sourceFormat = file.processingFormat
        let ratio = analyzerFormat.sampleRate / sourceFormat.sampleRate

        while file.framePosition < file.length {
            guard let source = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: Self.fileReadChunk
            ) else { return }

            do {
                try file.read(into: source)
            } catch {
                return
            }
            guard source.frameLength > 0 else { return }

            let capacity = AVAudioFrameCount(ceil(Double(source.frameLength) * ratio)) + 1
            guard let converted = AVAudioPCMBuffer(
                pcmFormat: analyzerFormat,
                frameCapacity: capacity
            ) else { return }

            let input = ConverterInput(source)
            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, outputStatus in
                if input.wasSupplied {
                    outputStatus.pointee = .noDataNow
                    return nil
                }
                input.wasSupplied = true
                outputStatus.pointee = .haveData
                return input.buffer
            }

            // `.inputRanDry` é o caminho normal aqui: a capacidade de saída tem
            // uma folga de um frame, então o conversor nunca chega a enchê-la e
            // nunca reporta `.haveData`. O que importa é ter saído áudio.
            guard conversionError == nil,
                  status == .haveData || status == .inputRanDry,
                  converted.frameLength > 0
            else { return }

            continuation.yield(AnalyzerInput(buffer: converted))
            await Task.yield()
        }
    }

    func stop() async {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioBridge?.finish()
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            await analyzer?.cancelAndFinishNow()
        }
        await resultTask?.value
        resultTask = nil
        audioBridge = nil
        audioEngine = nil
        analyzer = nil
        resetClockOnNextAudio = false
    }

    private func silenceHandler() -> @Sendable (CMTime) -> Void {
        { [weak self] time in
            Task(priority: .utility) { await self?.finalize(through: time) }
        }
    }

    private func finalize(through time: CMTime) async {
        try? await analyzer?.finalize(through: time)
    }

    private func preparePipeline() async throws -> PreparedPipeline {
        let options = SpeechAnalyzer.Options(
            priority: isMeeting ? .utility : .high,
            modelRetention: .lingering
        )

        switch mode {
        case .lowLatency:
            guard let locale = await DictationTranscriber.supportedLocale(
                equivalentTo: requestedLocale
            ) else {
                throw SpeechPipelineError.unsupportedLocale(requestedLocale.identifier)
            }
            // O preset de ditado vem sem pontuação — é por isso que o texto
            // sai corrido. Ligar a opção usa o mesmo modelo, sem custo de
            // latência; o SpeechTranscriber do modo de precisão já pontua.
            var preset: DictationTranscriber.Preset = isMeeting ? .longDictation : .progressiveShortDictation
            preset.transcriptionOptions.insert(.punctuation)
            let transcriber = DictationTranscriber(locale: locale, preset: preset)
            try await ensureAssets(for: [transcriber], key: "dictation-\(locale.identifier)")
            let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)
            try await analyzer.setContext(analysisContext())
            return .dictation(analyzer, transcriber)

        case .quality:
            guard SpeechTranscriber.isAvailable else {
                throw SpeechPipelineError.unavailable
            }
            guard let locale = await SpeechTranscriber.supportedLocale(
                equivalentTo: requestedLocale
            ) else {
                throw SpeechPipelineError.unsupportedLocale(requestedLocale.identifier)
            }
            let transcriber = SpeechTranscriber(
                locale: locale,
                preset: isMeeting ? .transcription : .progressiveTranscription
            )
            try await ensureAssets(for: [transcriber], key: "speech-\(locale.identifier)")
            let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)
            try await analyzer.setContext(analysisContext())
            return .speech(analyzer, transcriber)
        }
    }

    private static let verifiedAssets = Mutex<Set<String>>([])

    private func ensureAssets(for modules: [any SpeechModule], key: String) async throws {
        guard !Self.verifiedAssets.withLock({ $0.contains(key) }) else { return }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
        Self.verifiedAssets.withLock { _ = $0.insert(key) }
    }

    private func resetRunState(at instant: ContinuousClock.Instant = ContinuousClock().now) {
        startedAt = instant
        metrics = .empty
        finalizedSegments = []
        volatileSegment = ""
    }

    private func startConsumingResults(
        from prepared: PreparedPipeline,
        onEvent: @escaping EventHandler
    ) {
        resultTask = Task(priority: isMeeting ? .utility : .high) { [weak self] in
            do {
                switch prepared {
                case .speech(_, let transcriber):
                    for try await result in transcriber.results {
                        guard !Task.isCancelled else { return }
                        await self?.consume(
                            text: result.text,
                            isFinal: result.isFinal,
                            range: result.range,
                            onEvent: onEvent
                        )
                    }
                case .dictation(_, let transcriber):
                    for try await result in transcriber.results {
                        guard !Task.isCancelled else { return }
                        await self?.consume(
                            text: result.text,
                            isFinal: result.isFinal,
                            range: result.range,
                            onEvent: onEvent
                        )
                    }
                }
            } catch {
                // Analyzer cancellation terminates the result stream with an error.
            }
        }
    }

    private func consume(
        text attributedText: AttributedString,
        isFinal: Bool,
        range: CMTimeRange,
        onEvent: @escaping EventHandler
    ) async {
        let text = String(attributedText.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let clock = ContinuousClock()
        let wallSeconds = startedAt.map { $0.duration(to: clock.now).seconds }
        if metrics.firstPartialMilliseconds == nil,
           let wallSeconds {
            let speechStartSeconds = CMTimeGetSeconds(range.start)
            if speechStartSeconds.isFinite {
                // Exclude silence before the first recognized phrase. This is
                // the latency a dictation UI actually makes the user feel.
                metrics.firstPartialMilliseconds = max(
                    0,
                    wallSeconds - speechStartSeconds
                ) * 1_000
            }
        }

        if isFinal {
            metrics.finalCount += 1
            finalizedSegments.append(text)
            volatileSegment = ""
        } else {
            metrics.partialCount += 1
            volatileSegment = text
        }

        if let wallSeconds {
            let audioEndSeconds = CMTimeGetSeconds(range.end)
            if audioEndSeconds.isFinite {
                metrics.latestPipelineLagMilliseconds = max(0, wallSeconds - audioEndSeconds) * 1_000
            }
        }

        let combined = (finalizedSegments + [volatileSegment])
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        await onEvent(TranscriptEvent(accumulatedText: combined, metrics: metrics))
    }
}

private enum PreparedPipeline: Sendable {
    case speech(SpeechAnalyzer, SpeechTranscriber)
    case dictation(SpeechAnalyzer, DictationTranscriber)

    var analyzer: SpeechAnalyzer {
        switch self {
        case .speech(let analyzer, _), .dictation(let analyzer, _): analyzer
        }
    }

    var modules: [any SpeechModule] {
        switch self {
        case .speech(_, let transcriber): [transcriber]
        case .dictation(_, let transcriber): [transcriber]
        }
    }
}

private final class AudioInputBridge: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let analyzerFormat: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let onGateClosed: @Sendable (CMTime) -> Void
    private let lock = NSLock()
    private var analyzerFramePosition: Int64 = 0
    private var yieldedEnd: Int64 = 0
    private var silentSeconds: Double = 0
    private var isGateOpen = false
    private var preroll: AVAudioPCMBuffer?
    private var hasPreroll = false

    private static let speechThreshold: Float = 0.003
    private static let hangoverSeconds: Double = 0.8

    init(
        sourceFormat: AVAudioFormat,
        analyzerFormat: AVAudioFormat,
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        onGateClosed: @escaping @Sendable (CMTime) -> Void
    ) throws {
        guard let converter = AVAudioConverter(from: sourceFormat, to: analyzerFormat) else {
            throw SpeechPipelineError.unavailable
        }
        self.converter = converter
        self.analyzerFormat = analyzerFormat
        self.continuation = continuation
        self.onGateClosed = onGateClosed
    }

    func receive(_ source: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }

        if Self.rms(of: source) >= Self.speechThreshold {
            if !isGateOpen {
                converter.reset()
                isGateOpen = true
                if hasPreroll, let preroll {
                    convert(preroll, from: analyzerFramePosition - analyzerFrames(of: preroll))
                }
                hasPreroll = false
            }
            silentSeconds = 0
            convert(source, from: analyzerFramePosition)
            return
        }

        if isGateOpen {
            silentSeconds += Double(source.frameLength) / source.format.sampleRate
            if silentSeconds <= Self.hangoverSeconds {
                convert(source, from: analyzerFramePosition)
                return
            }
            isGateOpen = false
            onGateClosed(analyzerTime(analyzerFramePosition))
        }
        keepAsPreroll(source)
        analyzerFramePosition += analyzerFrames(of: source)
    }

    func finish() {
        continuation.finish()
    }

    private func convert(_ source: AVAudioPCMBuffer, from position: Int64) {
        let ratio = analyzerFormat.sampleRate / source.format.sampleRate
        let capacity = AVAudioFrameCount(ceil(Double(source.frameLength) * ratio)) + 1
        guard let converted = AVAudioPCMBuffer(
            pcmFormat: analyzerFormat,
            frameCapacity: capacity
        ) else { return }

        let input = ConverterInput(source)
        var conversionError: NSError?
        let status = converter.convert(to: converted, error: &conversionError) { _, outputStatus in
            if input.wasSupplied {
                outputStatus.pointee = .noDataNow
                return nil
            }
            input.wasSupplied = true
            outputStatus.pointee = .haveData
            return input.buffer
        }

        guard status == .haveData, conversionError == nil else { return }
        let start = max(position, yieldedEnd)
        yieldedEnd = start + Int64(converted.frameLength)
        analyzerFramePosition = max(analyzerFramePosition, yieldedEnd)
        continuation.yield(AnalyzerInput(buffer: converted, bufferStartTime: analyzerTime(start)))
    }

    private func keepAsPreroll(_ source: AVAudioPCMBuffer) {
        guard let sourceChannels = source.floatChannelData else { return }
        if preroll == nil
            || preroll?.format != source.format
            || (preroll?.frameCapacity ?? 0) < source.frameLength {
            preroll = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength)
        }
        guard let preroll, let prerollChannels = preroll.floatChannelData else { return }
        let planes = source.format.isInterleaved ? 1 : Int(source.format.channelCount)
        let floats = Int(source.frameLength) * source.stride
        for plane in 0..<planes {
            prerollChannels[plane].update(from: sourceChannels[plane], count: floats)
        }
        preroll.frameLength = source.frameLength
        hasPreroll = true
    }

    private func analyzerFrames(of buffer: AVAudioPCMBuffer) -> Int64 {
        Int64((Double(buffer.frameLength) * analyzerFormat.sampleRate / buffer.format.sampleRate).rounded())
    }

    private func analyzerTime(_ frame: Int64) -> CMTime {
        CMTime(value: frame, timescale: CMTimeScale(analyzerFormat.sampleRate))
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

private extension Duration {
    var seconds: Double {
        let components = self.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    var milliseconds: Double {
        seconds * 1_000
    }
}
