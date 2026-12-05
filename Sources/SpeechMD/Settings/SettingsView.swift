import AppKit
import SwiftUI

private enum SettingsPane: CaseIterable, Identifiable {
    case general, shortcut, transcription, capture, permissions, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: t("Geral", "General")
        case .shortcut: t("Atalho", "Shortcut")
        case .transcription: t("Transcrição", "Transcription")
        case .capture: t("Captura", "Capture")
        case .permissions: t("Permissões", "Permissions")
        case .about: t("Sobre", "About")
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .shortcut: "keyboard"
        case .transcription: "waveform"
        case .capture: "record.circle"
        case .permissions: "lock.shield"
        case .about: "info.circle"
        }
    }
}

private enum IslandStyle: CaseIterable, Identifiable {
    case recording, always, hidden

    var id: Self { self }

    var title: String {
        switch self {
        case .recording: t("Só gravando", "Recording")
        case .always: t("Sempre", "Always")
        case .hidden: t("Nenhuma", "None")
        }
    }
}

struct SettingsView: View {
    @Bindable var settings: AppSettings

    @State private var pane = SettingsPane.general
    @State private var refreshedAt = Date()
    @State private var inputDevices = AudioInputDevice.available
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(SettingsPane.allCases) { item in
                    SidebarRow(title: item.title, symbol: item.systemImage, isSelected: item == pane, width: 170, pill: pill) {
                        withAnimation(Theme.snappy) { pane = item }
                    }
                }
                Spacer()
                VersionLabel().padding(.leading, 11)
            }
            .padding(.horizontal, 10)
            .padding(.top, 48)
            .padding(.bottom, 16)
            .frame(width: 190)
            .background(Theme.sidebarBackground)
            .animation(Theme.snappy, value: pane)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(pane.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.bottom, 4)
                    content
                }
                .padding(.horizontal, 28)
                .padding(.top, 36)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.canvas)
        }
        .frame(width: 720, height: 520)
        .ignoresSafeArea()
        .id(settings.localeIdentifier)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshedAt = Date()
            inputDevices = AudioInputDevice.available
        }
    }

    @ViewBuilder
    private var content: some View {
        switch pane {
        case .general:
            DividedCard {
                SettingsRow(title: t("Tema", "Theme")) {
                    Picker("", selection: $settings.appearance) {
                        ForEach(AppAppearance.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            DividedCard {
                toggle(t("Ocultar da Dock ao fechar", "Hide from Dock on close"), $settings.hideFromDockWhenClosed)
                toggle(t("Ocultar da Dock sempre", "Always hide from Dock"), $settings.alwaysHideFromDock)
            }
            DividedCard {
                toggle(t("Som", "Sound"), $settings.soundFeedback)
                    .onChange(of: settings.soundFeedback) { _, isOn in if isOn { Feedback.start.play(sound: true, haptic: false) } }
                toggle(t("Retorno tátil", "Haptics"), $settings.hapticFeedback)
                    .onChange(of: settings.hapticFeedback) { _, isOn in if isOn { Feedback.start.play(sound: false, haptic: true) } }
            }
        case .shortcut:
            DividedCard {
                SettingsRow(title: t("Tecla do ditado", "Dictation key"), subtitle: t("Segure para falar. Dois toques travam.", "Hold to speak. Double tap to lock.")) {
                    ShortcutRecorderView(binding: $settings.hotkey).frame(width: Theme.controlWidth)
                }
            }
        case .transcription:
            DividedCard {
                SettingsRow(title: t("Idioma da fala", "Spoken language")) {
                    SettingsPicker(selection: $settings.localeIdentifier, options: [("pt-BR", "Português (BR)"), ("en-US", "English (US)"), ("es-ES", "Español")])
                }
                SettingsRow(title: t("Modo", "Mode")) {
                    SettingsPicker(selection: $settings.recognitionMode, options: RecognitionMode.allCases.map { ($0, $0.label) })
                }
                SettingsRow(title: t("Microfone", "Microphone")) {
                    SettingsPicker(
                        selection: $settings.inputDeviceUID,
                        options: [("", t("Padrão do sistema", "System default"))] + inputDevices.map { ($0.id, $0.name) }
                    )
                }
            }
            DividedCard {
                modelToggle(t("Escrever em Markdown", "Write in Markdown"), $settings.formatAsMarkdown)
                modelToggle(t("Suavizar linguagem", "Soften language"), $settings.softenLanguage)
                modelToggle(t("Corrigir termos", "Fix terms"), $settings.polishTerms)
            }
        case .capture:
            DividedCard {
                toggle(t("Áudio dos outros participantes", "Other participants' audio"), $settings.captureSystemAudio)
                SettingsRow(title: t("Detectar reuniões", "Detect meetings")) {
                    SettingsPicker(selection: $settings.meetingDetection, options: MeetingDetectionMode.allCases.map { ($0, $0.label) })
                }
                IslandPicker(selection: islandStyle)
            }
        case .permissions:
            DividedCard {
                ForEach(SystemPermission.allCases) { permission in
                    SettingsRow(title: permission.title, subtitle: permission.reason) {
                        if permission.isGranted {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .help(t("Concedida", "Granted"))
                        } else {
                            Button(t("Permitir", "Allow")) { permission.request() }
                                .buttonStyle(QuietButtonStyle())
                                .pointerStyle(.link)
                        }
                    }
                }
            }
            .id(refreshedAt)
        case .about:
            DividedCard {
                SettingsRow(title: "speech.md", subtitle: t("Versão \(Updater.shared.currentVersion)", "Version \(Updater.shared.currentVersion)")) {
                    UpdateStatus()
                }
            }
            DividedCard {
                LinkRow(title: "GitHub", url: Links.repository) {
                    BrandIcon.github.renderingMode(.template).resizable().scaledToFit().frame(width: 14, height: 14)
                }
                LinkRow(title: t("Patrocinar", "Sponsor"), url: Links.sponsor) {
                    Image(systemName: "heart")
                }
                LinkRow(title: "@andersonbrdev", url: Links.profile) {
                    BrandIcon.x.renderingMode(.template).resizable().scaledToFit().frame(width: 13, height: 13)
                }
            }
        }
    }

    private var islandStyle: Binding<IslandStyle> {
        Binding {
            !settings.showIsland ? .hidden : settings.islandAlwaysVisible ? .always : .recording
        } set: { style in
            settings.showIsland = style != .hidden
            settings.islandAlwaysVisible = style == .always
        }
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>, subtitle: String? = nil, disabled: Bool = false) -> some View {
        SettingsRow(title: title, subtitle: subtitle) {
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
        }
    }

    private func modelToggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        toggle(
            title,
            isOn,
            subtitle: TextPolish.isAvailable ? nil : t("Requer Apple Intelligence.", "Requires Apple Intelligence."),
            disabled: !TextPolish.isAvailable
        )
    }
}

private struct IslandPicker: View {
    @Binding var selection: IslandStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t("Ilha", "Island"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            HStack(spacing: 12) {
                ForEach(IslandStyle.allCases) { style in
                    tile(style)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .animation(Theme.snappy, value: selection)
    }

    private func tile(_ style: IslandStyle) -> some View {
        let isSelected = selection == style
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { selection = style } label: {
            VStack(spacing: 8) {
                preview(style)
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                    .background(Theme.muted, in: shape)
                    .overlay { shape.strokeBorder(Color.accentColor, lineWidth: 2).opacity(isSelected ? 1 : 0) }
                Text(style.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
    }

    @ViewBuilder
    private func preview(_ style: IslandStyle) -> some View {
        switch style {
        case .recording: notch(Image(systemName: "waveform"), width: 56)
        case .always: notch(Image(systemName: "mic.fill"), width: 40)
        case .hidden:
            Image(systemName: "eye.slash")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func notch(_ icon: Image, width: CGFloat) -> some View {
        icon
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: width, height: 18)
            .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7, style: .continuous))
            .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .padding(.vertical, 4)
    }
}

private struct LinkRow<Icon: View>: View {
    let title: String
    let url: URL
    @ViewBuilder let icon: Icon

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 10) {
                icon.foregroundStyle(Theme.textSecondary).frame(width: 16)
                Text(title).foregroundStyle(Theme.textPrimary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
    }
}

private struct SettingsPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]

    @State private var isHovering = false
    @State private var anchor = MenuAnchorView()

    private var currentLabel: String { options.first { $0.value == selection }?.label ?? "" }

    var body: some View {
        HStack(spacing: 6) {
            Text(currentLabel)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isHovering ? Theme.textPrimary : Theme.textTertiary)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .frame(width: Theme.controlWidth, height: 26)
        .background(isHovering ? Theme.surfaceHover : Theme.muted, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .pointerStyle(.link)
        .onHover { isHovering = $0 }
        .onTapGesture {
            PopUpMenu.show(
                options.map { option in
                    PopUpMenu.Item(title: option.label, isOn: option.value == selection) { selection = option.value }
                },
                from: anchor
            )
        }
        .animation(Theme.snappy, value: isHovering)
        .background { MenuAnchor(view: anchor) }
    }
}

struct AppMark: View {
    var size: CGFloat = 26

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

struct VersionLabel: View {
    var body: some View {
        HStack(spacing: 7) {
            Text(t("Versão \(Updater.shared.currentVersion)", "Version \(Updater.shared.currentVersion)"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
            UpdateStatus(size: 12)
        }
    }
}

struct UpdateStatus: View {
    var size: CGFloat = 15

    private var updater: Updater { .shared }

    var body: some View {
        Button(action: act) {
            Group {
                if busy {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: size, weight: .medium))
                        .foregroundStyle(tint)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: size + 8, height: size + 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(busy ? nil : .link)
        .disabled(busy)
        .help(tooltip)
    }

    private var busy: Bool { updater.state == .checking || updater.state == .installing }

    private func act() {
        if case .available = updater.state { updater.installAvailable() } else { updater.check() }
    }

    private var symbol: String {
        switch updater.state {
        case .upToDate: "checkmark.circle.fill"
        case .available: "arrow.down.circle.fill"
        case .failed: "exclamationmark.circle"
        default: "arrow.clockwise.circle"
        }
    }

    private var tint: Color {
        switch updater.state {
        case .upToDate: .green
        case .available: .accentColor
        case .failed: .orange
        default: Theme.textSecondary
        }
    }

    private var tooltip: String {
        switch updater.state {
        case .idle: t("Procurar atualizações", "Check for updates")
        case .checking: t("Procurando…", "Checking…")
        case .upToDate: t("Você está na versão mais recente. Clique pra procurar de novo.", "You're on the latest version. Click to check again.")
        case .available(let version, _): t("Versão \(version) disponível. Clique pra atualizar.", "Version \(version) available. Click to update.")
        case .installing: t("Atualizando…", "Updating…")
        case .failed(let message): t("Falhou: \(message). Clique pra tentar de novo.", "Failed: \(message). Click to retry.")
        }
    }
}
