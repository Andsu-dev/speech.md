import AppKit
import SwiftUI

/// Tokens visuais do notetaker. Trocar a paleta inteira acontece aqui.
enum Theme {
    static let sidebarBackground = gray(light: 0.967, dark: 0.028)
    static let canvas = gray(light: 0.993, dark: 0.048)
    static let surface = gray(light: 1.0, dark: 0.077)
    static let surfaceHover = gray(light: 0.921, dark: 0.141)
    static let muted = gray(light: 0.941, dark: 0.122)

    static let textPrimary = gray(light: 0.06, dark: 0.961)
    static let textSecondary = gray(light: 0.411, dark: 0.573)
    static let textTertiary = gray(light: 0.60, dark: 0.42)

    static let border = gray(light: 0.889, dark: 0.15)
    static let accent = textPrimary
    static let onAccent = gray(light: 0.993, dark: 0.048)
    static let selection = textPrimary.opacity(0.065)
    static let highlight = color(light: (0.86, 0.58, 0.12), dark: (0.96, 0.72, 0.30))
    static let live = color(light: (0.90, 0.26, 0.24), dark: (0.95, 0.38, 0.35))

    /// Fundo dos cards pretos, com `.white` por cima nos dois temas.
    static let contrastSurface = gray(light: 0.06, dark: 0.141)

    static let shadow = Color.black.opacity(0.05)

    /// Largura fixa da coluna de controle nos ajustes: selects do mesmo tamanho.
    static let controlWidth: CGFloat = 180

    static let cornerRadius: CGFloat = 10
    static let cardRadius: CGFloat = 12
    static let contentInset: CGFloat = 8

    static var snappy: Animation { .spring(response: 0.3, dampingFraction: 0.85) }

    private static func gray(light: Double, dark: Double) -> Color {
        color(light: (light, light, min(1, light + 0.004)), dark: (dark, dark, dark + 0.004))
    }

    private static func color(
        light: (Double, Double, Double),
        dark: (Double, Double, Double)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let tone = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: tone.0, green: tone.1, blue: tone.2, alpha: 1)
        })
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            trailing
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct PillButtonStyle: ButtonStyle {
    var fill: Color = Theme.accent
    var foreground: Color = Theme.onAccent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.86 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButton(configuration: configuration)
    }

    private struct QuietButton: View {
        let configuration: ButtonStyleConfiguration

        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(isHovering ? Theme.textPrimary.opacity(0.1) : Theme.selection, in: Capsule())
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .onHover { isHovering = $0 }
                .animation(Theme.snappy, value: isHovering)
                .animation(Theme.snappy, value: configuration.isPressed)
        }
    }
}

extension View {
    func cardSurface(_ fill: Color = Theme.surface) -> some View {
        background {
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(fill)
                .shadow(color: Theme.shadow, radius: 1, y: 0.5)
                .shadow(color: Theme.shadow, radius: 8, y: 2)
        }
    }
}
