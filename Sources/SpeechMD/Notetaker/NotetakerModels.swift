import SwiftUI

enum NavSection: CaseIterable, Identifiable {
    case dictation, notetaker, files, dictionary

    var id: Self { self }

    var title: String {
        switch self {
        case .dictation: t("Falar", "Speak")
        case .notetaker: t("Reuniões", "Meetings")
        case .files: t("Arquivos", "Files")
        case .dictionary: t("Dicionário", "Dictionary")
        }
    }

    var systemImage: String {
        switch self {
        case .dictation: "mic"
        case .notetaker: "record.circle"
        case .files: "waveform.badge.plus"
        case .dictionary: "text.book.closed"
        }
    }
}

enum Links {
    static let repository = URL(string: "https://github.com/Andsu-dev/speech.md")!
    static let sponsor = URL(string: "https://github.com/sponsors/Andsu-dev")!
    static let profile = URL(string: "https://x.com/andersonbrdev")!
}

struct Meeting: Identifiable {
    let id = UUID()
    let startedAt: Date
    let duration: TimeInterval
    let you: String
    let others: String

    var title: String {
        let time = startedAt.formatted(date: .omitted, time: .shortened)
        return t("Reunião de \(time)", "Meeting at \(time)")
    }

    var participants: Int { others.isEmpty ? 1 : 2 }
    var excerpt: String { you.isEmpty ? others : you }
    var transcript: String { [you, others].filter { !$0.isEmpty }.joined(separator: "\n\n") }
    var wordCount: Int { transcript.split(whereSeparator: \.isWhitespace).count }

    var formattedDuration: String {
        let minutes = Int(duration) / 60
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h \(minutes % 60)min"
    }
}

struct MeetingDay: Identifiable {
    let id: Date
    let label: String
    let meetings: [Meeting]

    static func group(_ meetings: [Meeting]) -> [MeetingDay] {
        let calendar = Calendar.current
        return Dictionary(grouping: meetings) { calendar.startOfDay(for: $0.startedAt) }
            .sorted { $0.key > $1.key }
            .map { day, meetings in
                let label = calendar.isDateInToday(day) ? t("Hoje", "Today")
                    : calendar.isDateInYesterday(day) ? t("Ontem", "Yesterday")
                    : day.formatted(.dateTime.day().month(.wide))
                return MeetingDay(id: day, label: label, meetings: meetings.sorted { $0.startedAt > $1.startedAt })
            }
    }
}

struct StatsRailView: View {
    let meetings: [Meeting]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            stat("\(meetings.count)", "reuniões na semana")
            stat(String(format: "%.1f", meetings.reduce(0) { $0 + $1.duration } / 3_600), "horas transcritas")
            stat(meetings.reduce(0) { $0 + $1.wordCount }.formatted(), "palavras")
        }
        .padding(22)
        .frame(width: 292, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .shadow(color: Theme.shadow, radius: 1, y: 0.5)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
