import AVFoundation
import CoreMedia
import ScreenCaptureKit

struct CapturedAudioBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

final class SystemAudioCapture: NSObject, SCStreamOutput, @unchecked Sendable {
    static var format: AVAudioFormat? { AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1) }

    private let queue = DispatchQueue(label: "dev.anderson.speech-md.system-audio", qos: .userInteractive)
    private let onAudio: @Sendable (CapturedAudioBuffer) -> Void
    private var stream: SCStream?

    init(onAudio: @escaping @Sendable (CapturedAudioBuffer) -> Void) {
        self.onAudio = onAudio
    }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw SpeechPipelineError.noDisplay }
        let own = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])

        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 1
        configuration.width = 2
        configuration.height = 2
        configuration.queueDepth = 1
        configuration.minimumFrameInterval = CMTime(seconds: 1, preferredTimescale: 600)
        configuration.showsCursor = false

        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        self.stream = stream
        try await stream.startCapture()
    }

    func stop() async {
        guard let stream else { return }
        try? await stream.stopCapture()
        try? stream.removeStreamOutput(self, type: .audio)
        self.stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, sampleBuffer.dataReadiness == .ready,
              let description = sampleBuffer.formatDescription?.audioStreamBasicDescription,
              let format = AVAudioFormat(
                standardFormatWithSampleRate: description.mSampleRate,
                channels: AVAudioChannelCount(description.mChannelsPerFrame)
              )
        else { return }
        let frames = AVAudioFrameCount(sampleBuffer.numSamples)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList
        ) == noErr else { return }
        onAudio(CapturedAudioBuffer(buffer: buffer))
    }
}
