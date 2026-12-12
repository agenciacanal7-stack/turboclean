import SwiftUI
import AppKit

struct CleanView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore
    @State private var showConfirm = false
    @State private var expanded: Set<String> = []
    @State private var showFDAHelp = false

    private let columns = [GridItem(.adaptive(minimum: 330), spacing: 14)]

    private var step: Int {
        if cleaner.isCleaning { return 2 }
        if cleaner.isScanning || cleaner.results.isEmpty { return 0 }
        return 1
    }

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    ScreenHeader(theme: theme, title: "Limpeza", subtitle: headline, symbol: "sparkles")
                    if !cleaner.results.isEmpty && !cleaner.isBusy {
                        AIAskButton(theme: theme, title: "IA: o que limpar?") { AIPrompts.clean(cleaner) }
                    }
                    StepsIndicator(theme: theme, current: step)
                    TurbineView(theme: theme, speed: turbineSpeed, size: 58)
                        .padding(.leading, 10)
                }
                HStack {
                    VolumePicker {
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    }
                    Spacer()
                    EmptyTrashButton {
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    }
                    Button {
                        SoundFX.shared.play(.whoosh)
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    } label: {
                        Label("Analisar de novo", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                    .disabled(cleaner.isBusy)
                }
                if let msg = cleaner.trashMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "trash.circle.fill").foregroundColor(theme.primary)
                        Text(msg).font(.mono(11)).foregroundColor(theme.text).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button { cleaner.trashMessage = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).foregroundColor(theme.dim)
                    }
                    .padding(10)
                    .neonPanel(theme, glow: false)
                }
                if !cleaner.fullDiskAccess && (app.selectedVolume?.isRoot ?? true) {
                    fdaBanner(theme)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 26)
            .padding(.bottom, 12)

            if cleaner.isScanning || cleaner.results.isEmpty {
                HackerLog(lines: cleaner.logLines, theme: theme)
                    .padding(.horizontal, 26)
                    .frame(maxHeight: cleaner.results.isEmpty ? .infinity : 130)
                    .padding(.bottom, 8)
            }

            if !cleaner.results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        summary(theme)
                        section(theme, group: .safe,
                                title: "LIMPEZA SEGURA",
                                subtitle: "Lixo de verdade. Já vem marcado: o Mac recria o que precisar.",
                                color: theme.primary)
                        section(theme, group: .review,
                                title: "REVISE ANTES",
                                subtitle: "Coisas suas que provavelmente não servem mais. Vão para a Lixeira.",
                                color: theme.accent)
                        Label("Dica: feche o WhatsApp, os navegadores e outros apps antes de limpar. Itens de apps abertos ficam desmarcados.", systemImage: "lightbulb")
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
        .onChange(of: cleaner.isCleaning) { cleaning in
            if !cleaning { app.refreshVolumes() }
        }
        .alert("Confirmar limpeza", isPresented: $showConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpar agora", role: .destructive) {
                cleaner.clean(volume: app.selectedVolume, safeMode: app.safeMode, protected: app.protectedFolders, history: history)
            }
        } message: {
            Text(cleaner.confirmationMessage(safeMode: app.safeMode))
        }
        .sheet(isPresented: $showFDAHelp) {
            FullDiskAccessHelp()
                .environmentObject(app)
                .environmentObject(cleaner)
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
        if cleaner.isCleaning { return "Limpando…" }
        if cleaner.isScanning { return cleaner.progressText }
        if cleaner.results.isEmpty { return "Escolha o disco e clique em Analisar" }
        if cleaner.totalSize == 0 { return "Nada para limpar. Seu Mac está turbinado ✨" }
        return "Encontramos \(formatBytes(cleaner.totalSize)). Revise e clique em Limpar."
    }

    private func summary(_ theme: Theme) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ENCONTRADO")
                    .font(.mono(10, .bold))
                    .foregroundColor(theme.dim)
                Text(formatBytes(cleaner.totalSize))
                    .font(.mono(34, .black))
                    .foregroundColor(theme.text)
                    .neonGlow(theme.primary, radius: 6)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("MARCADO PARA LIMPAR: \(formatBytes(cleaner.selectedSize))")
                        .font(.mono(11, .bold))
                        .foregroundColor(theme.secondary)
                    Spacer()
                    Button(cleaner.allSelected ? "Desmarcar todos" : "Selecionar todos") {
                        if cleaner.allSelected { cleaner.deselectAll() } else { cleaner.selectAll() }
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.accent))
                    .disabled(cleaner.isBusy || cleaner.totalSize == 0)
                }
                NeonProgressBar(theme: theme, value: cleaner.totalSize > 0 ? Double(cleaner.selectedSize) / Double(cleaner.totalSize) : 0)
            }
        }
        .padding(16)
        .neonPanel(theme, color: theme.secondary)
    }

    @ViewBuilder
    private func section(_ theme: Theme, group: CategoryGroup, title: String, subtitle: String, color: Color) -> some View {
        let results = cleaner.resultsIn(group)
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title)
                        .font(.mono(13, .black))
                        .foregroundColor(color)
                        .neonGlow(color, radius: 4)
                    Text(subtitle)
                        .font(.mono(10))
                        .foregroundColor(theme.dim)
                    Spacer()
                    Text(formatBytes(results.reduce(0) { $0 + $1.totalSize }))
                        .font(.mono(12, .bold))
                        .foregroundColor(theme.text)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(results) { result in
                        CategoryCard(result: result, isExpanded: expanded.contains(result.id)) {
                            if expanded.contains(result.id) { expanded.remove(result.id) } else { expanded.insert(result.id) }
                        }
                    }
                }
            }
        }
    }

    private func fdaBanner(_ theme: Theme) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.open.trianglebadge.exclamationmark")
                .font(.system(size: 22))
                .foregroundColor(theme.danger)
            VStack(alignment: .leading, spacing: 2) {
                Text("Libere a limpeza completa")
                    .font(.mono(12, .bold))
                    .foregroundColor(theme.text)
                Text("Sem “Acesso Total ao Disco”, o macOS esconde a Lixeira, o WhatsApp e outros lugares que mais acumulam lixo.")
                    .font(.mono(10))
                    .foregroundColor(theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Como liberar") { showFDAHelp = true }
                .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true))
        }
        .padding(12)
        .neonPanel(theme, color: theme.danger)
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
                Text(app.safeMode ? "Modo seguro ligado" : "Modo seguro desligado")
                    .font(.mono(10))
            }
            .foregroundColor(app.safeMode ? theme.primary : theme.danger)
            .help("Modo seguro: itens pessoais (WhatsApp, instaladores, apps) vão para a Lixeira. Caches e temporários são apagados direto, para liberar espaço de verdade.")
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

// MARK: - Botão Esvaziar Lixeira

struct EmptyTrashButton: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore
    var big = false
    var onDone: (() -> Void)? = nil
    @State private var confirm = false

    var body: some View {
        let theme = app.theme
        Button {
            cleaner.refreshTrashSize()
            confirm = true
        } label: {
            HStack(spacing: 8) {
                if cleaner.isEmptyingTrash {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "trash.slash.fill")
                }
                Text(cleaner.isEmptyingTrash ? "Esvaziando…" : "Esvaziar Lixeira")
            }
        }
        .buttonStyle(NeonButtonStyle(color: theme.danger, big: big))
        .disabled(cleaner.isEmptyingTrash || cleaner.isBusy)
        .alert("Esvaziar a Lixeira?", isPresented: $confirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Esvaziar", role: .destructive) {
                cleaner.emptyTrash(history: history, onDone: onDone)
            }
        } message: {
            Text(cleaner.trashSize.map { "\(formatBytes($0)) serão apagados para sempre. Isso não pode ser desfeito." }
                 ?? "Tudo o que está na Lixeira será apagado para sempre. Isso não pode ser desfeito.")
        }
    }
}

// MARK: - Ajuda do Acesso Total ao Disco

struct FullDiskAccessHelp: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 16) {
            Text("LIBERAR A LIMPEZA COMPLETA")
                .font(.mono(18, .black))
                .foregroundColor(theme.primary)
            Text("É uma permissão do próprio macOS. Você faz uma vez só.")
                .font(.mono(11))
                .foregroundColor(theme.dim)
            VStack(alignment: .leading, spacing: 10) {
                stepRow(theme, "1", "Clique em “Abrir Ajustes” aqui embaixo.")
                stepRow(theme, "2", "Na lista “Acesso Total ao Disco”, ligue a chave do TurboClean. Se ele não aparecer, clique no + e escolha TurboClean na pasta Aplicativos.")
                stepRow(theme, "3", "O Mac vai pedir para reabrir o TurboClean. Clique em “Encerrar e Reabrir”.")
                stepRow(theme, "4", "Pronto! Clique em “Analisar de novo”: a Lixeira e o WhatsApp vão aparecer.")
            }
            HStack {
                Button("Abrir Ajustes") {
                    cleaner.openFullDiskAccessSettings()
                }
                .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                Spacer()
                Button("Fechar") { dismiss() }
                    .buttonStyle(NeonButtonStyle(color: theme.dim))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(26)
        .frame(width: 560)
        .background(theme.background)
        .preferredColorScheme(.dark)
    }

    private func stepRow(_ theme: Theme, _ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n)
                .font(.mono(12, .black))
                .foregroundColor(theme.background)
                .frame(width: 22, height: 22)
                .background(Circle().fill(theme.primary))
            Text(text)
                .font(.mono(12))
                .foregroundColor(theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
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
    @State private var hovering = false
    @State private var burst = false
    @State private var lastSize: Int64 = -1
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
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if result.definition.id == "trash" || result.definition.id == "voltrash" {
                            modeIcon("flame.fill", theme.danger, "Apaga de vez (definitivo)")
                        } else if DiskScanner.effectiveMode(for: result.definition, safeMode: app.safeMode) == .moveToTrash {
                            modeIcon("trash.fill", theme.accent, "Vai para a Lixeira (dá para recuperar)")
                        } else {
                            modeIcon("bolt.fill", theme.primary, "Apaga e libera na hora (o Mac recria sozinho)")
                        }
                        if result.items.contains(where: { $0.inUse }) {
                            modeIcon("exclamationmark.triangle.fill", theme.danger, "Tem app aberto usando: feche para limpar tudo")
                        }
                    }
                }
                Spacer()
                HelpButton(theme: theme, text: result.definition.detail)
                NeonCheckBox(theme: theme, state: state) { cleaner.toggleCategory(result) }
                    .disabled(result.items.isEmpty || cleaner.isBusy)
            }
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
        .overlay {
            if burst {
                DisintegrateParticles(color: theme.primary, count: 60)
                DisintegrateParticles(color: theme.secondary, count: 30)
            }
        }
        .onAppear { lastSize = result.totalSize }
        .onChange(of: result.totalSize) { newSize in
            if lastSize > newSize {
                burst = true
                SoundFX.shared.play(.zap, minInterval: 0.2)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { burst = false }
            }
            lastSize = newSize
        }
        .neonPanel(theme, color: state == .off ? (hovering ? theme.accent : theme.dim) : theme.primary, glow: state != .off || hovering)
        .scaleEffect(hovering ? 1.012 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { inside in
            hovering = inside
            if inside { SoundFX.shared.play(.hover, minInterval: 0.06) }
        }
    }

    private func modeIcon(_ symbol: String, _ color: Color, _ help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(color)
            .neonGlow(color, radius: 3)
            .help(help)
    }
}
