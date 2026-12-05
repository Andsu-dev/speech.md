import SwiftUI

struct DictationView: View {
    let session: DictationSession
    let hotkey: HotkeyBinding
    let onToggle: () -> Void

    @State private var needsPermission = !TextInserter.isTrusted

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if needsPermission {
                    permissionCard
                }

                header

                if session.isRunning {
                    liveCard
                }

                if session.history.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(t("HISTÓRICO", "HISTORY"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                                .tracking(0.6)
                            Spacer()
                            Button(t("Limpar tudo", "Clear all")) { session.clearHistory() }
                                .controlSize(.small)
                                .pointerStyle(.link)
                        }

                        VStack(spacing: 0) {
                            ForEach(Array(session.history.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    Divider().overlay(Theme.border)
                                }
                                DictationRow(
                                    dictation: item,
                                    onDelete: { session.delete(item) }
                                )
                            }
                        }
                        .cardSurface()
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 30)
        }
        .onAppear { needsPermission = !TextInserter.isTrusted }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            needsPermission = !TextInserter.isTrusted
        }
    }

    private var header: some View {
        PageHeader(title: headerTitle, subtitle: instructions) {
            HotkeyLabel(binding: hotkey)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Theme.muted, in: Capsule())

            Button(action: onToggle) {
                HStack(spacing: 7) {
                    Image(systemName: session.isRunning ? "stop.fill" : "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text(session.isRunning ? t("Parar", "Stop") : t("Falar", "Speak"))
                }
            }
            .buttonStyle(session.isRunning ? PillButtonStyle(fill: Theme.live, foreground: .white) : PillButtonStyle())
            .pointerStyle(.link)
        }
    }

    private var headerTitle: String {
        guard session.isRunning else { return t("Escrever falando", "Write by speaking") }
        return t("Ouvindo…", "Listening…")
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Circle().fill(Theme.live).frame(width: 6, height: 6)
                Text(t("Transcrevendo", "Transcribing"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.live)
                    .tracking(0.4)
            }
            Text(session.liveText.isEmpty ? t("Fale algo…", "Say something…") : session.liveText)
                .font(.system(size: 14))
                .foregroundStyle(session.liveText.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(18)
        .cardSurface()
    }

    private var instructions: String {
        t(
            "Segure \(hotkey.displayString) e fale: ao soltar, o texto é colado no app em foco. Dois toques rápidos travam a gravação até o toque seguinte.",
            "Hold \(hotkey.displayString) and speak: on release the text is pasted into the focused app. Two quick taps keep it recording until the next tap."
        )
    }

    private var permissionCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 18))
                .foregroundStyle(Theme.highlight)
            VStack(alignment: .leading, spacing: 3) {
                Text(t("Falta permissão de Acessibilidade", "Accessibility permission missing"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(t("Sem ela o texto é transcrito mas não consegue ser colado no app em foco.", "Without it the text is transcribed but cannot be pasted into the focused app."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            Button {
                SystemPermission.accessibility.requestIfPossible()
            } label: {
                Text(t("Permitir", "Allow"))
            }
            .buttonStyle(PillButtonStyle())
            .pointerStyle(.link)
        }
        .padding(16)
        .background(Theme.highlight.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.cursor")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text(t("Nada transcrito ainda", "Nothing transcribed yet"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(t("Clique em Falar ou use \(hotkey.displayString) de qualquer app.", "Click Speak or press \(hotkey.displayString) from any app."))
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }
}

private struct DictationRow: View {
    let dictation: Dictation
    let onDelete: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(dictation.createdAt, format: .dateTime.hour().minute())
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .frame(width: 52, alignment: .leading)

            Text(dictation.text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 2) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(dictation.text, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 28, height: 28)
                }
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 28, height: 28)
                }
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .opacity(isHovering ? 1 : 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(isHovering ? Theme.selection : .clear)
        .onHover { isHovering = $0 }
        .animation(Theme.snappy, value: isHovering)
    }
}
