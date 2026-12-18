import SwiftUI
import AppKit

/// Pesados & Clones (F3): unifica Arquivos Grandes, Duplicados, Fotos Parecidas e Cópias entre HDs
/// em abas limpas e cards em grade (Arcade Vintage, menos texto, foco visual).
struct LargeFilesView: View {
    enum HubTab: String, CaseIterable, Identifiable {
        case large, dupes, similar, crossdupes
        var id: String { rawValue }
        var title: String {
            switch self {
            case .large: return "Grandes"
            case .dupes: return "Duplicados (Pasta)"
            case .similar: return "Fotos Parecidas"
            case .crossdupes: return "Entre Discos"
            }
        }
        var symbol: String {
            switch self {
            case .large: return "arrow.up.doc.fill"
            case .dupes: return "doc.on.doc.fill"
            case .similar: return "photo.stack.fill"
            case .crossdupes: return "externaldrive.badge.checkmark"
            }
        }
    }

    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LargeFilesStore
    @EnvironmentObject var history: HistoryStore
    @State private var tab: HubTab = .large
    @State private var showConfirm = false

    private let cardGrid = [GridItem(.adaptive(minimum: 270), spacing: 14)]

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            // Barra de abas limpa no topo
            HStack(spacing: 10) {
                ForEach(HubTab.allCases) { item in
                    Button {
                        SoundFX.shared.play(.click)
                        tab = item
                        if item == .large { store.mode = .large }
                        if item == .dupes { store.mode = .duplicates }
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.mono(12, .bold))
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: tab == item))
                }
                Spacer()
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 10)

            Divider().background(theme.primary.opacity(0.25))

            switch tab {
            case .similar:
                SimilarMediaView()
            case .crossdupes:
                CrossDupesView()
            case .large, .dupes:
                mainContent(theme)
            }
        }
        .alert("Mandar para a Lixeira?", isPresented: $showConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Mandar para a Lixeira") {
                SoundFX.shared.play(.zap)
                store.moveSelectedToTrash(history: history, protected: app.protectedFolders)
            }
        } message: {
            Text("\(store.selected.count) arquivos (\(formatBytes(store.selectedSize))) vão para a Lixeira.")
        }
    }

    private func mainContent(_ theme: Theme) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 12) {
                        ScreenHeader(
                            theme: theme,
                            title: tab == .large ? "Arquivos Grandes" : "Arquivos Duplicados",
                            subtitle: tab == .large ? "Os maiores arquivos em caixinhas fáceis de revisar" : "Cópias idênticas — o original fica protegido",
                            symbol: tab.symbol
                        )
                        if store.hasScanned && !store.isWorking && ((tab == .large && !store.largeFiles.isEmpty) || (tab == .dupes && !store.groups.isEmpty)) {
                            AIAskButton(theme: theme, title: "IA: o que apagar?") { AIPrompts.large(store) }
                        }
                    }

                    // Caixa de controle compacta
                    HStack(spacing: 14) {
                        CRTIcon(theme: theme, symbol: "folder.fill", color: theme.primary, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("PASTA").font(.mono(9, .bold)).foregroundColor(theme.dim)
                            Text((store.folder.path as NSString).abbreviatingWithTildeInPath)
                                .font(.mono(13, .bold)).foregroundColor(theme.text)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if tab == .large {
                            HStack(spacing: 8) {
                                Text("Acima de \(formatBytes(Int64(store.minSizeMB * 1_048_576)))")
                                    .font(.mono(11, .bold)).foregroundColor(theme.primary)
                                Slider(value: $store.minSizeMB, in: 50...5000, step: 50)
                                    .frame(width: 140)
                            }
                        }
                        Button("Trocar") {
                            if let url = app.chooseFolder(message: "Onde procurar?", startAt: store.folder) {
                                store.folder = url
                            }
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))

                        Button {
                            store.mode = tab == .large ? .large : .duplicates
                            store.scan(protected: app.protectedFolders)
                        } label: {
                            Label("Procurar", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true))
                        .disabled(store.isWorking)
                    }
                    .padding(16)
                    .vintagePanel(theme, color: theme.primary)

                    if store.isWorking {
                        HStack(spacing: 14) {
                            TurbineView(theme: theme, speed: 0.7, size: 44)
                            Text(store.progressText).font(.mono(12, .bold)).foregroundColor(theme.text)
                        }
                        .padding(14)
                        .vintagePanel(theme, color: theme.secondary, lit: true)
                    }

                    if let msg = store.message {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(theme.secondary)
                            Text(msg).font(.mono(12, .bold)).foregroundColor(theme.text)
                            Spacer()
                        }
                        .padding(12)
                        .vintagePanel(theme, color: theme.secondary)
                    }

                    if store.hasScanned && !store.isWorking {
                        if tab == .large {
                            largeGrid(theme)
                        } else {
                            duplicatesGrid(theme)
                        }
                    }
                }
                .padding(26)
            }
            footer(theme)
        }
    }

    private func largeGrid(_ theme: Theme) -> some View {
        Group {
            if store.largeFiles.isEmpty {
                emptyBox(theme, title: "Nenhum arquivo desse tamanho", symbol: "checkmark.seal.fill")
            } else {
                LazyVGrid(columns: cardGrid, spacing: 14) {
                    ForEach(store.largeFiles) { file in
                        fileCard(theme, file, badge: nil)
                    }
                }
            }
        }
    }

    private func duplicatesGrid(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.groups.isEmpty {
                emptyBox(theme, title: "Nenhum duplicado encontrado", symbol: "checkmark.seal.fill")
            } else {
                HStack(spacing: 10) {
                    PanelLED(color: theme.secondary, on: true)
                    Text("\(store.groups.count) GRUPOS  ·  \(formatBytes(store.groups.reduce(0) { $0 + $1.wasted })) RECUPERÁVEIS")
                        .font(.mono(11, .black)).foregroundColor(theme.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14)], spacing: 14) {
                    ForEach(store.groups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(group.files.first?.url.lastPathComponent ?? "Arquivo")
                                    .font(.mono(13, .black)).foregroundColor(theme.text).lineLimit(1)
                                Spacer()
                                Pill("\(group.files.count) cópias · \(formatBytes(group.files.first?.size ?? 0))", color: theme.secondary)
                            }
                            ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                                dupeCompactRow(theme, file, isOriginal: index == 0)
                            }
                        }
                        .padding(14)
                        .vintagePanel(theme, color: theme.secondary)
                    }
                }
            }
        }
    }

    private func fileCard(_ theme: Theme, _ file: FoundFile, badge: String?) -> some View {
        let isSelected = store.selected.contains(file.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                    .resizable()
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.url.lastPathComponent)
                        .font(.mono(12, .black)).foregroundColor(theme.text).lineLimit(1)
                    Text((file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                        .font(.mono(9)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                NeonCheckBox(theme: theme, state: isSelected ? .on : .off) { store.toggle(file) }
            }
            HStack {
                Text(formatBytes(file.size))
                    .font(.mono(16, .black))
                    .foregroundColor(isSelected ? theme.secondary : theme.primary)
                if let badge { Pill(badge, color: theme.primary) }
                Spacer()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([file.url])
                } label: {
                    Label("Ver", systemImage: "folder")
                        .font(.mono(10, .bold))
                }
                .buttonStyle(.borderless)
                .foregroundColor(theme.dim)
            }
        }
        .padding(14)
        .vintagePanel(theme, color: isSelected ? theme.secondary : theme.primary, lit: isSelected)
        .onTapGesture { store.toggle(file) }
    }

    private func dupeCompactRow(_ theme: Theme, _ file: FoundFile, isOriginal: Bool) -> some View {
        let isSelected = store.selected.contains(file.id)
        return HStack(spacing: 8) {
            NeonCheckBox(theme: theme, state: isSelected ? .on : .off) { store.toggle(file) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Pill(isOriginal ? "ORIGINAL" : "CÓPIA", color: isOriginal ? theme.primary : theme.secondary)
                    Text(formatDate(file.modified)).font(.mono(9)).foregroundColor(theme.dim)
                }
                Text((file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.mono(10)).foregroundColor(theme.text).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .foregroundColor(theme.dim)
            .help("Mostrar no Finder")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.background.opacity(0.6)))
    }

    private func emptyBox(_ theme: Theme, title: String, symbol: String) -> some View {
        HStack(spacing: 14) {
            CRTIcon(theme: theme, symbol: symbol, color: theme.secondary, size: 48)
            Text(title).font(.mono(14, .bold)).foregroundColor(theme.text)
            Spacer()
        }
        .padding(18)
        .vintagePanel(theme, color: theme.secondary)
    }

    private func footer(_ theme: Theme) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("SELECIONADO").font(.mono(10, .bold)).foregroundColor(theme.dim)
                Text("\(formatBytes(store.selectedSize))  ·  \(store.selected.count) arquivos")
                    .font(.mono(16, .black)).foregroundColor(theme.text)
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
        .background(theme.panel.opacity(0.85))
        .overlay(Rectangle().fill(theme.primary.opacity(0.35)).frame(height: 1), alignment: .top)
    }
}
