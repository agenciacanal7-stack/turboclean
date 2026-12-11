import SwiftUI
import AppKit

struct CleanView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore
    @State private var showConfirm = false
    @State private var expanded: Set<String> = []

    private let columns = [GridItem(.adaptive(minimum: 320), spacing: 14)]

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    ScreenHeader(theme: theme, title: "Limpeza", subtitle: headline, symbol: "sparkles")
                    TurbineView(theme: theme, speed: turbineSpeed, size: 64)
                }
                HStack {
                    VolumePicker {
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    }
                    Spacer()
                    Button {
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    } label: {
                        Label("Analisar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                    .disabled(cleaner.isBusy)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .padding(.bottom, 14)

            if cleaner.isBusy || cleaner.results.isEmpty {
                HackerLog(lines: cleaner.logLines, theme: theme)
                    .padding(.horizontal, 26)
                    .frame(maxHeight: cleaner.results.isEmpty ? .infinity : 150)
            }

            if !cleaner.results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("O QUE PODE SER REMOVIDO")
                                .font(.mono(12, .bold))
                                .foregroundColor(theme.dim)
                            Spacer()
                            Button(cleaner.allSelected ? "Desmarcar todos" : "Selecionar todos") {
                                if cleaner.allSelected { cleaner.deselectAll() } else { cleaner.selectAll() }
                            }
                            .buttonStyle(NeonButtonStyle(color: theme.accent))
                            .disabled(cleaner.isBusy || cleaner.totalSize == 0)
                        }
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            ForEach(cleaner.visibleResults) { result in
                                CategoryCard(result: result, isExpanded: expanded.contains(result.id)) {
                                    if expanded.contains(result.id) { expanded.remove(result.id) } else { expanded.insert(result.id) }
                                }
                            }
                        }
                        Label("Dica: feche os navegadores e outros apps antes de limpar. Itens de apps abertos ficam desmarcados por segurança.", systemImage: "lightbulb")
                            .font(.mono(10))
                            .foregroundColor(theme.dim)
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 16)
                }
            }

            footer(theme)
        }
        .onAppear {
            if cleaner.results.isEmpty && !cleaner.isBusy {
                cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
            }
        }
        .alert("Confirmar limpeza", isPresented: $showConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpar agora", role: .destructive) {
                cleaner.clean(volume: app.selectedVolume, safeMode: app.safeMode, protected: app.protectedFolders, history: history)
            }
        } message: {
            Text(cleaner.confirmationMessage(safeMode: app.safeMode))
        }
    }

    private var turbineSpeed: Double {
        if cleaner.isCleaning { return 1 }
        if cleaner.isScanning {
            let gb = Double(cleaner.totalSize) / 1_073_741_824
            return min(1, 0.25 + gb / 8)
        }
        return 0.05
    }

    private var headline: String {
        if cleaner.isCleaning { return "Limpando… \(cleaner.progressText)" }
        if cleaner.isScanning { return cleaner.progressText }
        if cleaner.results.isEmpty { return "Escolha o disco e clique em Analisar" }
        if cleaner.totalSize == 0 { return "Nada para limpar. Seu Mac está turbinado ✨" }
        return "Encontramos \(formatBytes(cleaner.totalSize)) que podem ser removidos"
    }

    private func footer(_ theme: Theme) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("SELECIONADO")
                    .font(.mono(10, .bold))
                    .foregroundColor(theme.dim)
                Text("\(formatBytes(cleaner.selectedSize))  •  \(cleaner.selectedCount) itens")
                    .font(.mono(17, .black))
                    .foregroundColor(theme.text)
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: app.safeMode ? "lock.shield.fill" : "exclamationmark.shield")
                Text(app.safeMode ? "Modo seguro: vai para a Lixeira" : "Modo seguro desligado")
                    .font(.mono(10))
            }
            .foregroundColor(app.safeMode ? theme.primary : theme.danger)
            Button {
                showConfirm = true
            } label: {
                Label("Limpar agora", systemImage: "bolt.fill")
                    .frame(minWidth: 170)
            }
            .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
            .keyboardShortcut(.defaultAction)
            .disabled(cleaner.selectedCount == 0 || cleaner.isBusy)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(theme.panel.opacity(0.8))
        .overlay(Rectangle().fill(theme.primary.opacity(0.4)).frame(height: 1), alignment: .top)
    }
}

// MARK: - Modo hacker

struct HackerLog: View {
    let lines: [String]
    let theme: Theme

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text(line)
                            .font(.mono(11))
                            .foregroundColor(line.hasPrefix(">") ? theme.primary : theme.text.opacity(0.75))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .id(index)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .onChange(of: lines.count) { count in
                proxy.scrollTo(count - 1, anchor: .bottom)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.primary.opacity(0.35), lineWidth: 1))
    }
}

// MARK: - Card de categoria

struct CategoryCard: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    let result: CategoryResult
    let isExpanded: Bool
    let onToggleExpand: () -> Void

    private let maxVisibleItems = 200

    var body: some View {
        let theme = app.theme
        let state = cleaner.state(of: result)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(theme.primary.opacity(0.12))
                    Image(systemName: result.definition.symbol)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundColor(theme.primary)
                        .neonGlow(theme.primary, radius: 4)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 5) {
                    Text(result.definition.title)
                        .font(.mono(13, .bold))
                        .foregroundColor(theme.text)
                    HStack(spacing: 6) {
                        if result.definition.id == "trash" || result.definition.id == "voltrash" {
                            Pill("definitivo", color: theme.danger)
                        } else if DiskScanner.effectiveMode(for: result.definition, safeMode: app.safeMode) == .moveToTrash {
                            Pill("vai p/ Lixeira", color: theme.primary)
                        }
                        if !result.definition.selectedByDefault {
                            Pill("revise", color: theme.accent)
                        }
                    }
                }
                Spacer()
                NeonCheckBox(theme: theme, state: state) { cleaner.toggleCategory(result) }
                    .disabled(result.items.isEmpty || cleaner.isBusy)
            }
            Text(result.definition.detail)
                .font(.mono(10))
                .foregroundColor(theme.dim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            HStack(alignment: .lastTextBaseline) {
                Text(result.items.isEmpty ? "—" : formatBytes(result.totalSize))
                    .font(.mono(24, .black))
                    .foregroundColor(result.items.isEmpty ? theme.dim : theme.text)
                    .neonGlow(result.items.isEmpty ? .clear : theme.primary, radius: 4)
                Text(result.items.isEmpty ? "nada a limpar" : "\(result.items.count) itens")
                    .font(.mono(10))
                    .foregroundColor(theme.dim)
                Spacer()
                if !result.items.isEmpty {
                    Button(isExpanded ? "Ocultar" : "Ver itens") { onToggleExpand() }
                        .buttonStyle(.borderless)
                        .font(.mono(11, .bold))
                        .foregroundColor(theme.primary)
                }
            }
            .padding(.top, 10)

            if result.needsPermission {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").foregroundColor(theme.danger)
                    Text("O macOS bloqueou esta pasta. Ative o TurboClean em “Acesso Total ao Disco”.")
                        .font(.mono(10))
                        .foregroundColor(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Abrir Ajustes") { cleaner.openFullDiskAccessSettings() }
                        .buttonStyle(NeonButtonStyle(color: theme.danger))
                }
                .padding(.top, 10)
            }

            if isExpanded && !result.items.isEmpty {
                Rectangle().fill(theme.primary.opacity(0.25)).frame(height: 1).padding(.vertical, 10)
                VStack(spacing: 2) {
                    ForEach(Array(result.items.prefix(maxVisibleItems))) { item in
                        HStack(spacing: 8) {
                            NeonCheckBox(theme: theme, state: cleaner.isSelected(item) ? .on : .off) { cleaner.toggle(item) }
                                .disabled(cleaner.isBusy)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(item.name)
                                        .font(.mono(11, .semibold))
                                        .foregroundColor(theme.text)
                                        .lineLimit(1)
                                    if item.inUse { Pill("app aberto", color: theme.danger) }
                                }
                                Text(item.subtitle)
                                    .font(.mono(9))
                                    .foregroundColor(theme.dim)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Text(formatBytes(item.size))
                                .font(.mono(11))
                                .foregroundColor(theme.text)
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            } label: {
                                Image(systemName: "magnifyingglass")
                            }
                            .buttonStyle(.borderless)
                            .foregroundColor(theme.dim)
                            .help("Mostrar no Finder")
                        }
                    }
                    if result.items.count > maxVisibleItems {
                        Text("+ \(result.items.count - maxVisibleItems) itens menores")
                            .font(.mono(10))
                            .foregroundColor(theme.dim)
                    }
                }
            }
        }
        .padding(16)
        .neonPanel(theme, color: state == .off ? theme.dim : theme.primary, glow: state != .off)
    }
}
