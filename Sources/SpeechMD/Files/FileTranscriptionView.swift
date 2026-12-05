import SwiftUI
import UniformTypeIdentifiers

struct FileTranscriptionView: View {
    let model: FileTranscriptionModel
    let onChooseFile: () -> Void
    let onDrop: (URL) -> Void

    @State private var isTargeted = false

    var body: some View {
        Page {
            dropZone
            if !model.transcript.isEmpty { transcriptCard }
        }
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: model.isBusy ? "waveform" : "waveform.badge.plus")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(isTargeted ? Theme.textPrimary : Theme.textTertiary)
            Text(status.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(status.subtitle)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            if !model.isBusy {
                Button(t("Escolher arquivo…", "Choose file…"), action: onChooseFile)
                    .buttonStyle(PillButtonStyle())
                    .pointerStyle(.link)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 46)
        .cardSurface(isTargeted ? Theme.surfaceHover : Theme.surface)
        .scaleEffect(isTargeted ? 1.01 : 1)
        .animation(Theme.snappy, value: isTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in onDrop(url) }
            }
            return true
        }
    }

    private var transcriptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(title: t("Transcrição", "Transcript"))
                Spacer()
                if let factor = model.realtimeFactor {
                    Text(String(format: "%.1f× realtime", factor))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                }
                Button(t("Copiar", "Copy")) { copyToPasteboard(model.transcript) }
                    .controlSize(.small)
                    .pointerStyle(.link)
                Button(t("Salvar…", "Save…")) { model.save(suggestedName: fileName) }
                    .controlSize(.small)
                    .pointerStyle(.link)
            }
            Text(model.transcript)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(18)
        .cardSurface()
    }

    private var fileName: String {
        switch model.state {
        case .transcribing(let name), .done(let name): (name as NSString).deletingPathExtension
        default: "transcricao"
        }
    }

    private var status: (title: String, subtitle: String) {
        switch model.state {
        case .idle:
            (t("Transcrever um arquivo", "Transcribe a file"),
             t("Arraste um áudio aqui ou escolha do disco. Tudo roda no seu Mac.", "Drop an audio file here or pick one from disk. Everything runs on your Mac."))
        case .transcribing(let name):
            (t("Transcrevendo \(name)", "Transcribing \(name)"), t("Processando no dispositivo…", "Processing on device…"))
        case .done(let name):
            (name, t("Pronto. Arraste outro arquivo para transcrever de novo.", "Done. Drop another file to transcribe again."))
        case .failed(let message):
            (t("Não deu para transcrever", "Could not transcribe"), message)
        }
    }
}
