import SwiftUI

struct SidebarView: View {
    @Binding var selection: NavSection
    @Binding var isCollapsed: Bool

    @Namespace private var selectionPill
    @State private var stars: Int? = GitHubStars.cached

    private var width: CGFloat { isCollapsed ? 80 : 236 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.horizontal, isCollapsed ? 0 : 20)
                .padding(.top, isCollapsed ? 52 : 18)
                .padding(.bottom, isCollapsed ? 8 : 22)
                .frame(maxWidth: .infinity, alignment: isCollapsed ? .center : .leading)

            VStack(spacing: 2) {
                ForEach(NavSection.primary) { section in
                    NavRow(
                        section: section,
                        isSelected: section == selection,
                        isCollapsed: isCollapsed,
                        namespace: selectionPill,
                        action: { selection = section }
                    )
                }
            }
            .padding(.horizontal, isCollapsed ? 8 : 12)

            Spacer(minLength: 24)

            VStack(spacing: 2) {
                NavRow(
                    section: .settings,
                    isSelected: selection == .settings,
                    isCollapsed: isCollapsed,
                    namespace: selectionPill,
                    action: { selection = .settings }
                )
                LinkRow(
                    title: "GitHub",
                    icon: BrandIcon.github,
                    url: Links.repository,
                    isCollapsed: isCollapsed,
                    badge: stars.map(GitHubStars.format)
                )
                .task { stars = await GitHubStars.fetch() ?? stars }
                LinkRow(title: "@andersonbrdev", icon: BrandIcon.x, url: Links.profile, isCollapsed: isCollapsed)
            }
            .padding(.horizontal, isCollapsed ? 8 : 12)
            .padding(.bottom, 16)
        }
        .frame(width: width)
        .background(Theme.sidebarBackground)
        .overlay(alignment: .topTrailing) {
            collapseToggle
                .padding(.top, isCollapsed ? 48 : 16)
                .padding(.trailing, isCollapsed ? 0 : 10)
                .frame(maxWidth: isCollapsed ? .infinity : nil, alignment: isCollapsed ? .center : .trailing)
        }
        .animation(Theme.snappy, value: isCollapsed)
        .animation(Theme.snappy, value: selection)
    }

    private var brand: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Theme.contrastSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .shadow(color: Theme.shadow, radius: 2, y: 1)
            if !isCollapsed {
                Text("speech.md")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.2)
                    .fixedSize()
            }
        }
        .foregroundStyle(Theme.textPrimary)
        // some quando colapsado: o botão de expandir ocupa o mesmo canto
        .opacity(isCollapsed ? 0 : 1)
    }

    private var collapseToggle: some View {
        Button {
            isCollapsed.toggle()
        } label: {
            Image(systemName: "sidebar.leading")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(isCollapsed ? t("Expandir barra lateral", "Expand sidebar") : t("Recolher barra lateral", "Collapse sidebar"))
    }
}

private struct NavRow: View {
    let section: NavSection
    let isSelected: Bool
    let isCollapsed: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 19)
                if !isCollapsed {
                    Text(section.title)
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize()
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: isCollapsed ? .center : .leading)
            .padding(.horizontal, isCollapsed ? 0 : 11)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.selection)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                } else if isHovering {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.selection.opacity(0.6))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isHovering = $0 }
        .animation(Theme.snappy, value: isHovering)
        .help(isCollapsed ? section.title : "")
    }
}

private struct LinkRow: View {
    let title: String
    let icon: Image
    let url: URL
    let isCollapsed: Bool
    /// Texto pequeno à direita — hoje só a contagem de estrelas do repo.
    var badge: String?

    @State private var isHovering = false

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 11) {
                icon
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 14, height: 14)
                    .frame(width: 19)
                if !isCollapsed {
                    Text(title)
                        .font(.system(size: 13))
                        .fixedSize()
                    Spacer(minLength: 0)
                    if let badge {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                            Text(badge)
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                        }
                        .foregroundStyle(Theme.textTertiary)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10))
                        .opacity(isHovering ? 1 : 0)
                }
            }
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: isCollapsed ? .center : .leading)
            .padding(.horizontal, isCollapsed ? 0 : 11)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovering ? Theme.selection.opacity(0.6) : .clear)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isHovering = $0 }
        .animation(Theme.snappy, value: badge)
        .animation(Theme.snappy, value: isHovering)
        .help(isCollapsed ? title : "")
    }
}

/// Contagem de estrelas do repo. Uma chamada por abertura; o último valor
/// fica guardado pra o número já estar na tela antes da rede responder.
enum GitHubStars {
    private static let key = "githubStars"

    static var cached: Int? {
        UserDefaults.standard.object(forKey: key) as? Int
    }

    static func fetch() async -> Int? {
        guard let (data, _) = try? await URLSession.shared.data(from: Links.repositoryAPI),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let count = json["stargazers_count"] as? Int else { return nil }
        UserDefaults.standard.set(count, forKey: key)
        return count
    }

    static func format(_ count: Int) -> String {
        count < 1000
            ? "\(count)"
            : String(format: "%.1fk", Double(count) / 1000).replacingOccurrences(of: ".0k", with: "k")
    }
}
