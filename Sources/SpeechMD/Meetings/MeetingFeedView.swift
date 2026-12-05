import SwiftUI

struct MeetingFeedView: View {
    let days: [MeetingDay]
    let model: MeetingSession
    let elapsed: TimeInterval
    let capturesSystemAudio: Bool
    let onToggleMeeting: () -> Void
    let onUseMicrophoneOnly: () -> Void

    var body: some View {
        Page {
            if model.phase.isRunning {
                liveHeader
                HStack(alignment: .top, spacing: 14) {
                    channel(t("Você", "You"), systemImage: "person.fill", accent: Theme.textPrimary, model.you)
                    channel(t("Outros", "Others"), systemImage: "person.2.fill", accent: Theme.live, model.others)
                }
            } else {
                PageHeader(
                    title: t("Gravar reunião", "Record meeting"),
                    subtitle: t("Sua voz e a dos outros participantes, separadas e no seu Mac.", "Your voice and the other participants, on separate channels, on your Mac.")
                ) {
                    Button(action: onToggleMeeting) {
                        PillLabel(title: t("Começar", "Start"), systemImage: "record.circle")
                    }
                    .buttonStyle(PillButtonStyle())
                    .pointerStyle(.link)
                }
                if case .failed(let message) = model.phase { failureCard(message) }
                if days.isEmpty {
                    EmptyState(
                        systemImage: "waveform",
                        title: t("Nenhuma reunião gravada", "No meetings recorded"),
                        subtitle: t("Clique em Começar para gravar sua primeira reunião.", "Click Start to record your first meeting.")
                    )
                }
            }

            ForEach(days) { day in
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(title: day.label)
                    DividedCard {
                        ForEach(day.meetings) { MeetingRow(meeting: $0) }
                    }
                }
            }
        }
    }

    private var liveHeader: some View {
        HStack(spacing: 12) {
            Circle().fill(Theme.live).frame(width: 7, height: 7)
            Text(model.phase == .preparing ? t("Preparando modelo…", "Preparing model…") : t("Gravando", "Recording"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(Duration.seconds(elapsed), format: .time(pattern: .minuteSecond))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
            Spacer(minLength: 12)
            Button(action: onToggleMeeting) {
                PillLabel(title: t("Encerrar", "Finish"), systemImage: "stop.fill")
            }
            .buttonStyle(PillButtonStyle.live)
            .pointerStyle(.link)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .cardSurface()
    }

    private func channel(_ title: String, systemImage: String, accent: Color, _ channel: MeetingSession.Channel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 11))
                    .foregroundStyle(accent)
                    .frame(width: 24, height: 24)
                    .background(accent.opacity(0.12), in: Circle())
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                if let lag = channel.lagMilliseconds {
                    Text("\(Int(lag)) ms")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            ScrollView {
                Text(channel.text.isEmpty ? t("Aguardando áudio…", "Waiting for audio…") : channel.text)
                    .font(.system(size: 13))
                    .foregroundStyle(channel.text.isEmpty ? Theme.textTertiary : Theme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(minHeight: 180)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardSurface()
    }

    private func failureCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.live)
            VStack(alignment: .leading, spacing: 6) {
                Text(t("A gravação não começou", "Recording did not start"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if capturesSystemAudio {
                    HStack(spacing: 8) {
                        Button(t("Permitir", "Allow")) { SystemPermission.screenRecording.request() }
                            .buttonStyle(PillButtonStyle())
                            .pointerStyle(.link)
                        Button(t("Gravar só meu microfone", "Record my microphone only"), action: onUseMicrophoneOnly)
                            .font(.system(size: 12))
                            .controlSize(.small)
                            .pointerStyle(.link)
                    }
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .tintedCard(Theme.live)
    }
}

private struct MeetingRow: View {
    let meeting: Meeting

    var body: some View {
        HoverRow(verticalPadding: 16) {
            Text(meeting.startedAt, format: .dateTime.hour().minute())
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .frame(width: 66, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(meeting.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(meeting.excerpt)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Label(meeting.formattedDuration, systemImage: "clock")
                    Label("\(meeting.participants)", systemImage: "person.2")
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } actions: {
            RowButton(systemImage: "doc.on.doc") { copyToPasteboard(meeting.transcript) }
        }
    }
}
