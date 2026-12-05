import SwiftUI

struct SidebarView: View {
    @Binding var selection: NavSection
    @Binding var isCollapsed: Bool

    @Namespace private var pill

    private static let collapsedWidth: CGFloat = 59
    private static let expandedWidth: CGFloat = 236
    private var width: CGFloat { isCollapsed ? Self.collapsedWidth : Self.expandedWidth }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 14)
            ForEach(NavSection.allCases) { section in
                row(section.title, symbol: section.systemImage, isSelected: section == selection) {
                    withAnimation(Theme.snappy) { selection = section }
                }
            }
            row(t("Configurações", "Settings"), symbol: "slider.horizontal.3", isSelected: false) {
                AppDelegate.shared?.showSettings()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 44)
        .padding(.bottom, 10)
        .frame(width: width, alignment: .leading)
        .clipped()
        .background(Theme.sidebarBackground)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                if isCollapsed { toggle() }
            } label: {
                AppMark(size: 34)
                    .frame(width: 30, height: 30)
                    .background(Theme.selection, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .pointerStyle(isCollapsed ? .link : nil)
            .help(isCollapsed ? t("Expandir barra lateral", "Expand sidebar") : "")
            VStack(alignment: .leading, spacing: 1) {
                Text("speech.md")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                VersionLabel()
            }
            .fixedSize()
            Spacer(minLength: 4)
            Button(action: toggle) {
                Image(systemName: "sidebar.leading")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .help(t("Recolher barra lateral", "Collapse sidebar"))
        }
        .padding(.horizontal, 4)
        .frame(width: width - 20, alignment: .leading)
        .mask(alignment: .leading) {
            Rectangle().frame(width: isCollapsed ? 38 : width)
        }
    }

    private func row(_ title: String, symbol: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        SidebarRow(title: title, symbol: symbol, isSelected: isSelected, isCollapsed: isCollapsed, width: width - 20, pill: pill, action: action)
    }

    private func toggle() {
        withAnimation(.spring(duration: 0.32, bounce: 0)) { isCollapsed.toggle() }
    }
}

struct SidebarRow: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    var isCollapsed = false
    let width: CGFloat
    let pill: Namespace.ID
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5))
                    .frame(width: 16)
                Text(title)
                    .lineLimit(1)
                    .fixedSize()
                    .opacity(isCollapsed ? 0 : 1)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(isSelected || isHovering ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 11)
            .frame(width: width, height: 32, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.selection)
                        .padding(.vertical, 1)
                        .matchedGeometryEffect(id: "selection", in: pill)
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.selection.opacity(isHovering ? 0.6 : 0))
                        .padding(.vertical, 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .onHover { isHovering = $0 }
        .animation(Theme.snappy, value: isHovering)
        .help(isCollapsed ? title : "")
    }
}
