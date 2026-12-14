import SwiftUI
import AppKit

// MARK: - Histórico (sutil, limpo e sob demanda)

struct HistoryView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var history: HistoryStore
    @State private var confirmClear = false

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    ScreenHeader(
                        theme: theme,
                        title: "Histórico",
                        subtitle: "",
                        symbol: "clock.arrow.circlepath",
                        helpText: "Registro discreto de limpezas e organizações anteriores. Organizações podem ser desfeitas por aqui."
                    )
                    if !history.entries.isEmpty {
                        Button("Limpar lista") { confirmClear = true }
                            .buttonStyle(NeonButtonStyle(color: theme.dim))
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                    scoreBox(theme, "Espaço liberado", formatBytes(history.totalFreed), theme.primary)
                    scoreBox(theme, "Arquivos organizados", "\(history.filesOrganized)", theme.secondary)
                    scoreBox(theme, "Ações registradas", "\(history.entries.count)", theme.accent)
                }

                if let msg = history.lastUndoMessage {
                    HStack {
                        Image(systemName: "arrow.uturn.backward.circle.fill").foregroundColor(theme.primary)
                        Text(msg).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundColor(theme.text)
                        Spacer()
                        Button { history.lastUndoMessage = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless)
                            .foregroundColor(theme.dim)
                    }
                    .padding(12)
                    .neonPanel(theme)
                }

                if history.entries.isEmpty {
                    Text("Nada registrado ainda.")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(theme.dim)
                        .padding(.top, 16)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12)], spacing: 12) {
                    ForEach(history.entries) { entry in
                        HStack(spacing: 12) {
                            Image(systemName: entry.kind.symbol)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(entry.undone ? theme.dim : theme.primary)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(entry.title)
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundColor(theme.text)
                                        .lineLimit(1)
                                    if entry.undone { Pill("desfeito", color: theme.dim) }
                                }
                                Text(formatDate(entry.date))
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundColor(theme.dim)
                            }
                            Spacer()
                            if entry.bytes > 0 {
                                Text(formatBytes(entry.bytes))
                                    .font(.arcade(14, .heavy))
                                    .foregroundColor(theme.primary)
                            }
                            if entry.canUndo {
                                Button {
                                    SoundFX.shared.play(.undo)
                                    history.undo(entry)
                                } label: {
                                    Label("Desfazer", systemImage: "arrow.uturn.backward")
                                }
                                .buttonStyle(NeonButtonStyle(color: theme.secondary))
                            }
                        }
                        .padding(14)
                        .neonPanel(theme, color: entry.undone ? theme.dim : theme.primary, glow: false)
                    }
                }
            }
            .padding(26)
        }
        .alert("Limpar histórico?", isPresented: $confirmClear) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpar", role: .destructive) { history.clear() }
        } message: {
            Text("Só a lista é apagada. Depois disso, não dá mais para desfazer organizações antigas.")
        }
    }

    private func scoreBox(_ theme: Theme, _ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(theme.dim)
            Text(value)
                .font(.arcade(22, .heavy))
                .foregroundColor(color)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme, color: color, glow: false)
    }
}

// MARK: - Ajustes separados por assuntos (v5.1)

struct SettingsView: View {
    enum Topic: String, CaseIterable, Identifiable {
        case visual, aiVoice, security, auto, updates
        var id: String { rawValue }
        var title: String {
            switch self {
            case .visual: return "Visual"
            case .aiVoice: return "IA & Voz"
            case .security: return "Segurança"
            case .auto: return "Automático"
            case .updates: return "Atualizações"
            }
        }
        var symbol: String {
            switch self {
            case .visual: return "paintpalette.fill"
            case .aiVoice: return "sparkles"
            case .security: return "lock.shield.fill"
            case .auto: return "bolt.badge.automatic.fill"
            case .updates: return "arrow.down.circle.fill"
            }
        }
    }

    @AppStorage("watchdogEnabled") private var watchdogEnabled = true
    @EnvironmentObject var app: AppState
    @EnvironmentObject var background: BackgroundService
    @EnvironmentObject var achievements: AchievementStore
    @EnvironmentObject var startup: StartupStore
    @State private var topic: Topic = .visual
    @State private var chiptune = ChiptunePlayer.shared.enabled
    @State private var voice = MascotVoice.shared.enabled
    @AppStorage("lightEffects") private var lightEffects = false

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                ScreenHeader(
                    theme: theme,
                    title: "Ajustes",
                    subtitle: "Escolha um assunto abaixo para configurar",
                    symbol: "slider.horizontal.3"
                )

                // Assuntos clicáveis em grade limpa
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(Topic.allCases) { item in
                        let selected = topic == item
                        Button {
                            SoundFX.shared.play(.click)
                            withAnimation(.easeOut(duration: 0.15)) { topic = item }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 14, weight: .bold))
                                Text(item.title)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                Spacer(minLength: 0)
                                if selected { PanelLED(color: theme.background, on: true) }
                            }
                            .foregroundColor(selected ? Color.black : theme.text)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected ? theme.primary : theme.panel.opacity(0.9))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(selected ? theme.primary : theme.dim.opacity(0.3), lineWidth: 1.2)
                            )
                            .shadow(color: selected ? theme.primary.opacity(0.45) : .clear, radius: 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 22)
            .padding(.bottom, 14)

            Divider().background(theme.primary.opacity(0.25))

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch topic {
                    case .visual:
                        visualTopic(theme)
                    case .aiVoice:
                        aiVoiceTopic(theme)
                    case .security:
                        securityTopic(theme)
                    case .auto:
                        autoTopic(theme)
                    case .updates:
                        updatesTopic(theme)
                    }

                    Text("TurboClean v\(UpdateManager.shared.currentVersion) · feito sob medida para o Micael")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(theme.dim)
                        .padding(.top, 8)
                }
                .padding(26)
            }
        }
    }

    // MARK: Assunto 1 — Visual

    @ViewBuilder
    private func visualTopic(_ theme: Theme) -> some View {
        card(theme, "Tema do console", symbol: "paintpalette.fill") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(ThemeKind.allCases) { kind in
                    SkinTile(kind: kind, current: app.themeKind == kind, locked: !achievements.isUnlocked(kind)) {
                        SoundFX.shared.play(.whoosh)
                        app.themeKind = kind
                    }
                }
            }
        }

        card(theme, "Conforto visual", symbol: "leaf.fill") {
            HStack {
                Toggle(isOn: $lightEffects) {
                    Label("Modo calmo", systemImage: "leaf.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
                }
                .toggleStyle(.switch)
                HelpButton(theme: theme, text: "Reduz animações, brilho e movimento na tela. Ótimo para dias de cabeça cheia.", compact: true)
            }

            Toggle(isOn: $app.bootEnabled) {
                Label("Animação de abertura ao iniciar", systemImage: "tv.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)

            Button("Ver tour inicial novamente") { app.showTour = true }
                .buttonStyle(NeonButtonStyle(color: theme.primary))
        }
    }

    // MARK: Assunto 2 — IA & Voz

    @ViewBuilder
    private func aiVoiceTopic(_ theme: Theme) -> some View {
        card(theme, "Inteligência Artificial (Gemini)", symbol: "sparkles", helpText: "Ativa o Radar IA automático para sugerir melhorias de performance. Sua chave fica salva com segurança no cofre do Mac.") {
            AIKeySetup(theme: theme)
        }

        card(theme, "Voz do robô", symbol: "person.wave.2.fill") {
            Toggle(isOn: $voice) {
                Label("Robô falante", systemImage: "person.wave.2.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .onChange(of: voice) { v in
                MascotVoice.shared.enabled = v
                if v { MascotVoice.shared.sample() }
            }
            VoicePicker(theme: theme)
        }

        card(theme, "Sons e música", symbol: "speaker.wave.2.fill") {
            SoundSettings(theme: theme)
            Toggle(isOn: $chiptune) {
                Label("Música chiptune de fundo", systemImage: "music.note")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .onChange(of: chiptune) { v in ChiptunePlayer.shared.enabled = v }
        }
    }

    // MARK: Assunto 3 — Segurança

    @ViewBuilder
    private func securityTopic(_ theme: Theme) -> some View {
        card(theme, "Modo seguro", symbol: "lock.shield.fill", helpText: "Ligado: WhatsApp, Telegram, instaladores e apps vão primeiro para a Lixeira. Caches e temporários são apagados direto para liberar espaço na hora.") {
            Toggle(isOn: $app.safeMode) {
                Text("Enviar itens pessoais para a Lixeira primeiro")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
        }

        card(theme, "Pastas protegidas", symbol: "folder.badge.minus", helpText: "O TurboClean nunca limpa, organiza ou mexe em nada dentro das pastas protegidas.") {
            if app.protectedFolders.isEmpty {
                Text("Nenhuma pasta protegida.")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundColor(theme.dim)
            }
            ForEach(app.protectedFolders, id: \.self) { path in
                HStack {
                    Image(systemName: "lock.fill").foregroundColor(theme.primary)
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        app.protectedFolders.removeAll { $0 == path }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(theme.danger)
                }
            }
            Button {
                app.addProtectedFolder()
            } label: {
                Label("Proteger uma pasta", systemImage: "lock.shield")
            }
            .buttonStyle(NeonButtonStyle(color: theme.primary))
        }

        card(theme, "Permissões do macOS", symbol: "hand.raised.fill", helpText: "Necessário apenas para liberar a limpeza completa da Lixeira e do WhatsApp.") {
            Button("Abrir Acesso Total ao Disco") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(NeonButtonStyle(color: theme.accent))
        }
    }

    // MARK: Assunto 4 — Automático

    @ViewBuilder
    private func autoTopic(_ theme: Theme) -> some View {
        card(theme, "Piloto automático", symbol: "bolt.badge.automatic.fill") {
            HStack {
                Toggle(isOn: $watchdogEnabled) {
                    Label("Vigia de travamento", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
                }
                .toggleStyle(.switch)
                HelpButton(theme: theme, text: "Avisa quando algum app trava o processador ou consome memória demais. Ele nunca fecha nada sozinho.", compact: true)
            }

            HStack {
                Toggle(isOn: $background.autoCleanEnabled) {
                    Label("Autolimpeza quando o disco encher", systemImage: "bolt.badge.automatic.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
                }
                .toggleStyle(.switch)
                HelpButton(theme: theme, text: "Se o espaço livre ficar abaixo do limite escolhido, limpa apenas caches e temporários seguros (nunca documentos ou WhatsApp).", compact: true)
            }

            HStack(spacing: 10) {
                Text("Disparar abaixo de:")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(theme.dim)
                Slider(value: $background.thresholdGB, in: 2...50, step: 1)
                    .frame(maxWidth: 240)
                Text("\(Int(background.thresholdGB)) GB")
                    .font(.arcade(14, .heavy)).foregroundColor(theme.primary)
            }
            .disabled(!background.autoCleanEnabled)

            Toggle(isOn: $background.autoCleanTrash) {
                Label("Incluir Lixeira na autolimpeza", systemImage: "trash.fill")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .disabled(!background.autoCleanEnabled)

            Toggle(isOn: Binding(get: { startup.launchAtLogin }, set: { startup.setLaunchAtLogin($0) })) {
                Label("Abrir o TurboClean ao ligar o Mac", systemImage: "power")
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)

            if let msg = background.lastMessage {
                Text(msg).font(.system(size: 11, design: .rounded)).foregroundColor(theme.dim)
            }
        }
    }

    // MARK: Assunto 5 — Atualizações

    @ViewBuilder
    private func updatesTopic(_ theme: Theme) -> some View {
        card(theme, "Atualizações na nuvem", symbol: "arrow.down.circle.fill") {
            UpdateSettingsPanel(theme: theme)
        }
    }

    private func card<Content: View>(_ theme: Theme, _ title: String, symbol: String, helpText: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundColor(theme.secondary)
                Text(title).font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundColor(theme.text)
                if let helpText {
                    HelpButton(theme: theme, text: helpText, compact: true)
                }
                Spacer()
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vintagePanel(theme, color: theme.secondary)
    }
}

struct SoundSettings: View {
    let theme: Theme
    @State private var enabled = SoundFX.shared.enabled
    @State private var volume = Double(SoundFX.shared.volume)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $enabled) {
                Text("Sons 8-bit")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .onChange(of: enabled) { on in
                SoundFX.shared.enabled = on
                if on { SoundFX.shared.play(.found) }
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundColor(theme.dim)
                Slider(value: $volume, in: 0...1) { editing in
                    if !editing { SoundFX.shared.play(.click) }
                }
                .frame(maxWidth: 260)
                .onChange(of: volume) { v in SoundFX.shared.volume = Float(v) }
                Image(systemName: "speaker.wave.3.fill").foregroundColor(theme.dim)
            }
            .disabled(!enabled)
            HStack(spacing: 8) {
                Button("Testar boot") { SoundFX.shared.play(.boot) }
                Button("Testar laser") { SoundFX.shared.play(.zap) }
                Button("Testar fanfarra") { SoundFX.shared.play(.success) }
            }
            .buttonStyle(NeonButtonStyle(color: theme.accent))
            .disabled(!enabled)
        }
    }
}
