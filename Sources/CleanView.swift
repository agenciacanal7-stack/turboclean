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
                HStack(alignment: .center, spacing: 12) {
                    ScreenHeader(
                        theme: theme,
                        title: "Limpeza",
                        subtitle: headline,
                        symbol: "sparkles",
                        helpText: "Escolha um disco abaixo, marque as caixinhas que deseja limpar e clique em Limpar agora. Itens pessoais vão primeiro para a Lixeira quando o Modo Seguro está ligado."
                    )
                    if !cleaner.results.isEmpty && !cleaner.isScanning {
                        AIAskButton(theme: theme, title: "IA: o que limpar?") { AIPrompts.clean(cleaner) }
                    }
                    EmptyTrashButton {
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    }
                    Button {
                        SoundFX.shared.play(.whoosh)
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    } label: {
                        Label("Analisar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                    .disabled(cleaner.isBusy)
                }

                // Seção própria e destacada para os dispositivos/HDs conectados
                VolumePicker {
                    cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                }

                if let msg = cleaner.trashMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "trash.circle.fill").foregroundColor(theme.primary)
                        Text(msg).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundColor(theme.text).fixedSize(horizontal: false, vertical: true)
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
            .padding(.top, 22)
            .padding(.bottom, 12)

            if cleaner.isScanning || cleaner.results.isEmpty {
                HackerLog(lines: cleaner.logLines, theme: theme)
                    .padding(.horizontal, 26)
                    .frame(maxHeight: cleaner.results.isEmpty ? .infinity : 110)
                    .padding(.bottom, 8)
            }

            if !cleaner.results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        summary(theme)
                        if let aiMsg = cleaner.aiPickSummary {
                            HStack(spacing: 10) {
                                Image(systemName: "sparkles").foregroundColor(theme.accent)
                                Text(aiMsg)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(theme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button { cleaner.aiPickSummary = nil } label: { Image(systemName: "xmark") }
                                    .buttonStyle(.borderless).foregroundColor(theme.dim)
                            }
                            .padding(12)
                            .vintagePanel(theme, color: theme.accent, lit: true)
                        }
                        if cleaner.localSnapshotsCount > 0 {
                            HStack(spacing: 14) {
                                CRTIcon(theme: theme, symbol: "clock.arrow.2.circlepath", color: theme.secondary, size: 42, lit: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Snapshots do Time Machine (\(cleaner.localSnapshotsCount))")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundColor(theme.text)
                                    Text("Cópias locais ocultas que o macOS segura no SSD.")
                                        .font(.system(size: 12, design: .rounded))
                                        .foregroundColor(theme.dim)
                                }
                                Spacer()
                                Button {
                                    cleaner.thinSnapshots(history: history)
                                } label: {
                                    Label(cleaner.isThinningSnapshots ? "Liberando…" : "Liberar espaço", systemImage: "bolt.fill")
                                }
                                .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                                .disabled(cleaner.isThinningSnapshots)
                            }
                            .padding(14)
                            .vintagePanel(theme, color: theme.secondary)
                        }
                        section(
                            theme,
                            group: .safe,
                            title: "Limpeza segura",
                            helpText: "Lixo de verdade (caches, logs e temporários). Já vem marcado e o Mac recria o que precisar.",
                            color: theme.primary
                        )
                        section(
                            theme,
                            group: .review,
                            title: "Revise antes",
                            helpText: "Instaladores antigos, downloads esquecidos e restos de apps. Tudo aqui vai primeiro para a Lixeira.",
                            color: theme.accent
                        )
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 18)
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

    private var headline: String {
        if cleaner.isCleaning { return "Limpando seu Mac…" }
        if cleaner.isScanning { return cleaner.progressText }
        if cleaner.results.isEmpty { return "Escolha o disco e clique em Analisar" }
        if cleaner.totalSize == 0 { return "Tudo limpinho por aqui ✨" }
        return "\(formatBytes(cleaner.totalSize)) encontrados"
    }

    private func summary(_ theme: Theme) -> some View {
        HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 2) {
                Text("ENCONTRADO")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(theme.dim)
                Text(formatBytes(cleaner.totalSize))
                    .font(.arcade(32, .heavy))
                    .foregroundColor(theme.text)
                    .neonGlow(theme.primary, radius: 5)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Selecionado: \(formatBytes(cleaner.selectedSize))")
                        .font(.arcade(13, .bold))
                        .foregroundColor(theme.secondary)
                    Spacer()
                    Button {
                        cleaner.aiSmartSelect()
                    } label: {
                        Label(cleaner.isAIPicking ? "IA escolhendo…" : "Seleção IA", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: true))
                    .disabled(cleaner.isBusy || cleaner.isAIPicking || cleaner.totalSize == 0)
                    .help("A IA escolhe e marca automaticamente o que é seguro limpar agora.")

                    Button(cleaner.allSelected ? "Desmarcar tudo" : "Selecionar tudo") {
                        SoundFX.shared.play(.toggle)
                        if cleaner.allSelected { cleaner.deselectAll() } else { cleaner.selectAll() }
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.dim))
                    .disabled(cleaner.isBusy || cleaner.totalSize == 0)
                }
                NeonProgressBar(theme: theme, value: cleaner.totalSize > 0 ? Double(cleaner.selectedSize) / Double(cleaner.totalSize) : 0)
            }
        }
        .padding(18)
        .vintagePanel(theme, color: theme.secondary, lit: cleaner.selectedSize > 0)
    }

    @ViewBuilder
    private func section(_ theme: Theme, group: CategoryGroup, title: String, helpText: String, color: Color) -> some View {
        let results = cleaner.resultsIn(group)
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    PanelLED(color: color, on: true)
                    Text(title)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundColor(color)
                    HelpButton(theme: theme, text: helpText, compact: true)
                    Rectangle().fill(color.opacity(0.2)).frame(height: 1)
                    Text(formatBytes(results.reduce(0) { $0 + $1.totalSize }))
                        .font(.arcade(13, .bold))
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
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(theme.danger)
            Text("Libere o Acesso Total ao Disco para limpar também Lixeira e WhatsApp.")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Como liberar") { showFDAHelp = true }
                .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true))
        }
        .padding(12)
        .neonPanel(theme, color: theme.danger)
    }

    private func footer(_ theme: Theme) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PRONTO PARA LIMPAR")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(theme.dim)
                Text("\(formatBytes(cleaner.selectedSize))  ·  \(cleaner.selectedCount) itens")
                    .font(.arcade(18, .heavy))
                    .foregroundColor(theme.text)
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: app.safeMode ? "lock.shield.fill" : "exclamationmark.shield")
                Text(app.safeMode ? "Modo seguro" : "Modo direto")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                HelpButton(theme: theme, text: "Modo seguro ligado: itens pessoais (WhatsApp, instaladores e apps) vão para a Lixeira. Caches são apagados direto para liberar espaço na hora.", compact: true)
            }
            .foregroundColor(app.safeMode ? theme.primary : theme.danger)

            Button {
                showConfirm = true
            } label: {
                Label("Limpar agora", systemImage: "sparkles")
                    .frame(minWidth: 165)
            }
            .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
            .keyboardShortcut(.defaultAction)
            .disabled(cleaner.selectedCount == 0 || cleaner.isBusy)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(theme.panel.opacity(0.9))
        .overlay(Rectangle().fill(theme.primary.opacity(0.35)).frame(height: 1), alignment: .top)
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
                            .font(.code(11))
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
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.primary.opacity(0.35), lineWidth: 1))
    }
}

// MARK: - Card de categoria (seleção visual v5.1)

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
        let isPicked = state != .off
        let cardAccent: Color = result.items.isEmpty ? theme.dim : (isPicked ? theme.primary : theme.accent)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                CRTIcon(theme: theme, symbol: result.definition.symbol, color: cardAccent, size: 46, lit: isPicked)

                VStack(alignment: .leading, spacing: 4) {
                    Text(result.definition.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    HStack(spacing: 6) {
                        if result.definition.id == "trash" || result.definition.id == "voltrash" {
                            Pill("Definitivo", color: theme.danger)
                        } else if DiskScanner.effectiveMode(for: result.definition, safeMode: app.safeMode) == .moveToTrash {
                            Pill("Lixeira", color: theme.accent)
                        } else {
                            Pill("Seguro", color: theme.secondary)
                        }
                        if result.items.contains(where: { $0.inUse }) {
                            Pill("App aberto", color: theme.danger)
                        }
                    }
                }
                Spacer(minLength: 4)
                HelpButton(theme: theme, text: result.definition.detail, compact: true)
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(result.items.isEmpty ? "Vazio" : formatBytes(result.totalSize))
                        .font(.arcade(22, .heavy))
                        .foregroundColor(result.items.isEmpty ? theme.dim : (isPicked ? theme.primary : theme.text))
                    Text(result.items.isEmpty ? "nada para limpar" : "\(result.items.count) itens")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(theme.dim)
                }

                Spacer()

                if !result.items.isEmpty {
                    Button(isExpanded ? "Ocultar" : "Ver") { onToggleExpand() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(theme.dim)

                    // Botão de seleção tátil e bonito
                    Button {
                        SoundFX.shared.play(.toggle)
                        cleaner.toggleCategory(result)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: state == .on ? "checkmark.circle.fill" : (state == .mixed ? "minus.circle.fill" : "circle"))
                                .font(.system(size: 14, weight: .bold))
                            Text(state == .off ? "Marcar" : "Marcado")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(isPicked ? Color.black : theme.text)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(isPicked ? theme.primary : theme.background.opacity(0.65)))
                        .overlay(Capsule().stroke(isPicked ? theme.primary : theme.dim.opacity(0.4), lineWidth: 1.2))
                        .shadow(color: isPicked ? theme.primary.opacity(0.55) : .clear, radius: 6)
                    }
                    .buttonStyle(.plain)
                    .disabled(cleaner.isBusy)
                }
            }

            if result.needsPermission {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").foregroundColor(theme.danger)
                    Text("Ative em Acesso Total ao Disco.")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundColor(theme.text)
                    Spacer()
                    Button("Liberar") { cleaner.openFullDiskAccessSettings() }
                        .buttonStyle(NeonButtonStyle(color: theme.danger))
                }
            }

            if isExpanded && !result.items.isEmpty {
                Rectangle().fill(theme.primary.opacity(0.22)).frame(height: 1)
                VStack(spacing: 4) {
                    ForEach(Array(result.items.prefix(maxVisibleItems))) { item in
                        HStack(spacing: 8) {
                            NeonCheckBox(theme: theme, state: cleaner.isSelected(item) ? .on : .off) { cleaner.toggle(item) }
                                .disabled(cleaner.isBusy)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 5) {
                                    Text(item.name)
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundColor(theme.text)
                                        .lineLimit(1)
                                    if item.inUse { Pill("aberto", color: theme.danger) }
                                }
                                Text(item.subtitle)
                                    .font(.system(size: 10, design: .rounded))
                                    .foregroundColor(theme.dim)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Text(formatBytes(item.size))
                                .font(.arcade(11, .bold))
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
                            .font(.system(size: 10, design: .rounded))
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
        .vintagePanel(theme, color: isPicked ? theme.primary : (hovering ? theme.accent : theme.dim), lit: isPicked)
        .scaleEffect(hovering ? 1.012 : 1)
        .animation(.easeOut(duration: 0.14), value: hovering)
        .onHover { inside in
            hovering = inside
            if inside { SoundFX.shared.play(.hover, minInterval: 0.06) }
        }
    }
}
