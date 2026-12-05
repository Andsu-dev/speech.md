import ApplicationServices
import SwiftUI

struct DictationView: View {
    let session: DictationSession
    let hotkey: HotkeyBinding
    let onToggle: () -> Void

    @State private var needsPermission = !AXIsProcessTrusted()

    var body: some View {
        Page {
            if needsPermission { permissionCard }

            PageHeader(
                title: session.isRunning ? t("Ouvindo…", "Listening…") : t("Escrever falando", "Write by speaking"),
                subtitle: t(
                    "Segure \(hotkey.displayString) e fale: ao soltar, o texto é colado no app em foco. Dois toques rápidos travam a gravação até o toque seguinte.",
                    "Hold \(hotkey.displayString) and speak: on release the text is pasted into the focused app. Two quick taps keep it recording until the next tap."
                )
            ) {
                HotkeyLabel(binding: hotkey)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Theme.muted, in: Capsule())
                Button(action: onToggle) {
                    PillLabel(
                        title: session.isRunning ? t("Parar", "Stop") : t("Falar", "Speak"),
                        systemImage: session.isRunning ? "stop.fill" : "mic.fill"
                    )
                }
                .buttonStyle(session.isRunning ? PillButtonStyle.live : PillButtonStyle())
                .pointerStyle(.link)
            }

            if session.isRunning { liveCard }

            if session.history.isEmpty {
                EmptyState(
                    systemImage: "text.cursor",
                    title: t("Nada transcrito ainda", "Nothing transcribed yet"),
                    subtitle: t("Clique em Falar ou use \(hotkey.displayString) de qualquer app.", "Click Speak or press \(hotkey.displayString) from any app.")
                )
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionLabel(title: t("Histórico", "History"))
                        Spacer()
                        Button(t("Limpar tudo", "Clear all")) { session.history.removeAll() }
                            .controlSize(.small)
                            .pointerStyle(.link)
                    }
                    DividedCard {
                        ForEach(session.history) { item in
                            HoverRow {
                                Text(item.createdAt, format: .dateTime.hour().minute())
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.textSecondary)
                                    .monospacedDigit()
                                    .frame(width: 52, alignment: .leading)
                                Text(item.text)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.textPrimary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } actions: {
                                RowButton(systemImage: "doc.on.doc") { copyToPasteboard(item.text) }
                                RowButton(systemImage: "trash") { session.history.removeAll { $0.id == item.id } }
                            }
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            needsPermission = !AXIsProcessTrusted()
        }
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
            Button(t("Permitir", "Allow")) { SystemPermission.accessibility.request() }
                .buttonStyle(PillButtonStyle())
                .pointerStyle(.link)
        }
        .tintedCard(Theme.highlight)
    }
}
