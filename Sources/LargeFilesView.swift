import SwiftUI
import AppKit

struct LargeFilesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LargeFilesStore
    @EnvironmentObject var history: HistoryStore
    @State private var showConfirm = false

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        ScreenHeader(theme: theme, title: "Grandes e Duplicados", subtitle: "Ache o que ocupa mais espaço e as cópias repetidas", symbol: "doc.on.doc")
                        if store.hasScanned && !store.isWorking {
                            AIAskButton(theme: theme, title: "IA: o que posso apagar?") { AIPrompts.large(store) }
                        }
                    }

                    HStack(spacing: 12) {
                        ForEach(LargeMode.allCases) { mode in
                            Button(mode.title) {
                                store.mode = mode
                            }
                            .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: store.mode == mode))
                        }
                        Spacer()
                    }

                    HStack(spacing: 16) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 22))
                            .foregroundColor(theme.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Onde procurar")
                                .font(.mono(10, .bold))
                                .foregroundColor(theme.dim)
                            Text((store.folder.path as NSString).abbreviatingWithTildeInPath)
                                .font(.mono(13, .bold))
                                .foregroundColor(theme.text)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("Trocar pasta") {
                            if let url = app.chooseFolder(message: "Onde procurar arquivos grandes ou duplicados?", startAt: store.folder) {
                                store.folder = url
                            }
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                        Button {
                            store.scan(protected: app.protectedFolders)
                        } label: {
                            Label("Procurar", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true))
                        .disabled(store.isWorking)
                    }
                    .padding(16)
                    .neonPanel(theme, glow: false)

                    if store.mode == .large {
                        HStack(spacing: 12) {
                            Text("Maiores que")
                                .font(.mono(11))
                                .foregroundColor(theme.text)
                            Slider(value: $store.minSizeMB, in: 50...5000, step: 50)
                                .frame(maxWidth: 320)
                            Text(formatBytes(Int64(store.minSizeMB * 1_048_576)))
                                .font(.mono(12, .bold))
                                .foregroundColor(theme.primary)
                                .frame(width: 90, alignment: .leading)
                            Spacer()
                        }
                    } else {
                        Text("Compara o conteúdo dos arquivos (não só o nome). Arquivos menores que 1 MB são ignorados. O mais antigo de cada grupo fica guardado como original.")
                            .font(.mono(10))
                            .foregroundColor(theme.dim)
                    }

                    if store.isWorking {
                        HStack(spacing: 14) {
                            TurbineView(theme: theme, speed: 0.7, size: 46)
                            Text(store.progressText)
                                .font(.mono(12))
                                .foregroundColor(theme.text)
                        }
                    }

                    if let msg = store.message {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle.fill").foregroundColor(theme.primary)
                            Text(msg).font(.mono(11)).foregroundColor(theme.text)
                            Spacer()
                        }
                        .padding(12)
                        .neonPanel(theme)
                    }

                    if store.hasScanned && !store.isWorking {
                        if store.mode == .large {
                            largeList(theme)
                        } else {
                            duplicatesList(theme)
                        }
                    }
                }
                .padding(26)
            }
            footer(theme)
        }
        .alert("Mandar para a Lixeira?", isPresented: $showConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Mandar para a Lixeira") {
                SoundFX.shared.play(.zap)
                store.moveSelectedToTrash(history: history, protected: app.protectedFolders)
            }
        } message: {
            Text("\(store.selected.count) arquivos (\(formatBytes(store.selectedSize))) vão para a Lixeira. Dá para recuperar até você esvaziar a Lixeira.")
        }
    }

    private func largeList(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if store.largeFiles.isEmpty {
                Text("Nenhum arquivo desse tamanho por aqui.")
                    .font(.mono(12)).foregroundColor(theme.text)
            }
            ForEach(store.largeFiles) { file in
                fileRow(theme, file)
            }
        }
    }

    private func duplicatesList(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.groups.isEmpty {
                Text("Nenhum arquivo duplicado encontrado. 👾")
                    .font(.mono(12)).foregroundColor(theme.text)
            } else {
                Text("\(store.groups.count) grupos de cópias  •  \(formatBytes(store.groups.reduce(0) { $0 + $1.wasted })) desperdiçados")
                    .font(.mono(12, .bold))
                    .foregroundColor(theme.secondary)
            }
            ForEach(store.groups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(group.files.count) cópias de \(group.files.first?.url.lastPathComponent ?? "")  •  \(formatBytes(group.files.first?.size ?? 0)) cada")
                        .font(.mono(11, .bold))
                        .foregroundColor(theme.text)
                    ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                        fileRow(theme, file, badge: index == 0 ? "original" : nil)
                    }
                }
                .padding(12)
                .neonPanel(theme, color: theme.secondary, glow: false)
            }
        }
    }

    private func fileRow(_ theme: Theme, _ file: FoundFile, badge: String? = nil) -> some View {
        HStack(spacing: 8) {
            NeonCheckBox(theme: theme, state: store.selected.contains(file.id) ? .on : .off) { store.toggle(file) }
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(file.url.lastPathComponent)
                        .font(.mono(11, .semibold))
                        .foregroundColor(theme.text)
                        .lineLimit(1)
                    if let badge = badge { Pill(badge, color: theme.primary) }
                }
                Text((file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath + "  •  " + formatDate(file.modified))
                    .font(.mono(9))
                    .foregroundColor(theme.dim)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(formatBytes(file.size))
                .font(.mono(12, .bold))
                .foregroundColor(theme.text)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .foregroundColor(theme.dim)
            .help("Mostrar no Finder")
        }
        .padding(.vertical, 3)
    }

    private func footer(_ theme: Theme) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("SELECIONADO")
                    .font(.mono(10, .bold))
                    .foregroundColor(theme.dim)
                Text("\(formatBytes(store.selectedSize))  •  \(store.selected.count) arquivos")
                    .font(.mono(17, .black))
                    .foregroundColor(theme.text)
            }
            Spacer()
            Button {
                showConfirm = true
            } label: {
                Label("Mandar para a Lixeira", systemImage: "trash")
            }
            .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
            .disabled(store.selected.isEmpty || store.isWorking)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(theme.panel.opacity(0.8))
        .overlay(Rectangle().fill(theme.primary.opacity(0.4)).frame(height: 1), alignment: .top)
    }
}
