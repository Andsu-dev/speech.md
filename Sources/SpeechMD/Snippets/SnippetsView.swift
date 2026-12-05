import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SnippetsView: View {
    let store: SnippetStore

    @State private var editing: Snippet?
    @State private var importReport: String?
    @State private var importAnchor = MenuAnchorView()

    var body: some View {
        Page {
            PageHeader(
                title: t("Dicionário", "Dictionary"),
                subtitle: t("Fale o atalho e ele vira o texto completo: email, link, prompt que você repete sempre.", "Speak the shortcut and it becomes the full text: email, link, a prompt you repeat all the time.")
            ) {
                Button {
                    PopUpMenu.show(
                        [
                            PopUpMenu.Item(title: t("Importar do Wispr Flow", "Import from Wispr Flow"), isEnabled: WisprFlowImport.isAvailable) {
                                runImport(from: nil)
                            },
                            PopUpMenu.Item(title: t("Importar de um arquivo…", "Import from a file…")) { chooseFile() }
                        ],
                        from: importAnchor
                    )
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(QuietButtonStyle())
                .pointerStyle(.link)
                .help(t("Importar dicionário", "Import dictionary"))
                .background { MenuAnchor(view: importAnchor) }

                Button { editing = Snippet(trigger: "", expansion: "") } label: {
                    PillLabel(title: t("Novo atalho", "New shortcut"), systemImage: "plus")
                }
                .buttonStyle(PillButtonStyle())
                .pointerStyle(.link)
            }

            if store.snippets.isEmpty {
                EmptyState(
                    systemImage: "text.book.closed",
                    title: t("Nenhum atalho cadastrado", "No shortcuts yet"),
                    subtitle: t("Ex.: falar “meu email” vira seu endereço completo.", "Example: saying “my email” becomes your full address.")
                )
            } else {
                DividedCard {
                    ForEach(store.snippets) { snippet in
                        HoverRow(verticalPadding: 12) {
                            Text(snippet.trigger)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Theme.muted, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            if snippet.trigger != snippet.expansion {
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Theme.textTertiary)
                                    .padding(.top, 8)
                                Text(snippet.expansion)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                    .padding(.top, 5)
                            }
                            if snippet.isLearned {
                                Text(t("aprendida", "learned"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Theme.textTertiary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Theme.muted, in: Capsule())
                                    .padding(.top, 5)
                            }
                            Spacer(minLength: 0)
                        } actions: {
                            RowButton(systemImage: "pencil") { editing = snippet }
                            RowButton(systemImage: "trash") { store.delete(snippet) }
                        }
                    }
                }
            }
        }
        .alert(importReport ?? "", isPresented: Binding(get: { importReport != nil }, set: { if !$0 { importReport = nil } })) {
            Button("OK") { importReport = nil }
        }
        .sheet(item: $editing) { snippet in
            SnippetEditor(snippet: snippet) { updated in
                store.save(updated)
                editing = nil
            } onCancel: {
                editing = nil
            }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .commaSeparatedText, .plainText, .data]
        panel.allowsMultipleSelection = false
        panel.message = t(
            "Escolha o banco do Wispr Flow (flow.sqlite) ou um arquivo com os atalhos.",
            "Pick the Wispr Flow database (flow.sqlite) or a file with the shortcuts."
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        runImport(from: url)
    }

    private func runImport(from url: URL?) {
        do {
            let added = try WisprFlowImport.read(from: url)
            let saved = store.merge(added)
            importReport = saved == 0
                ? t("Nada novo: o dicionário já está aqui.", "Nothing new: the dictionary is already here.")
                : t("\(saved) atalhos importados do Wispr Flow.", "\(saved) shortcuts imported from Wispr Flow.")
        } catch {
            importReport = error.localizedDescription
        }
    }
}

private struct SnippetEditor: View {
    @State var snippet: Snippet
    let onSave: (Snippet) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(snippet.trigger.isEmpty ? t("Novo atalho", "New shortcut") : t("Editar atalho", "Edit shortcut"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)

            field(t("Quando eu falar", "When I say")) {
                TextField(t("meu email", "my email"), text: $snippet.trigger).textFieldStyle(.roundedBorder)
            }
            field(t("Escreva isto", "Write this")) {
                TextEditor(text: $snippet.expansion)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(height: 96)
                    .padding(6)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.border, lineWidth: 1) }
            }
            HStack {
                Spacer()
                Button(t("Cancelar", "Cancel"), action: onCancel)
                    .pointerStyle(.link)
                Button(t("Salvar", "Save")) { onSave(snippet) }
                    .buttonStyle(.borderedProminent)
                    .pointerStyle(.link)
                    .disabled(!snippet.isValid)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(Theme.canvas)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            content()
        }
    }
}
