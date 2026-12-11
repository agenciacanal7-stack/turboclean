import SwiftUI
import AppKit

struct HistoryView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var history: HistoryStore
    @State private var confirmClear = false

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(theme: theme, title: "Histórico", subtitle: "Tudo o que o TurboClean já fez, com opção de desfazer organizações", symbol: "clock.arrow.circlepath")

                HStack(spacing: 14) {
                    scoreBox(theme, "RECORDE DE ESPAÇO LIBERADO", formatBytes(history.totalFreed))
                    scoreBox(theme, "ARQUIVOS ORGANIZADOS", "\(history.filesOrganized)")
                    scoreBox(theme, "MISSÕES", "\(history.entries.count)")
                }

                if let msg = history.lastUndoMessage {
                    HStack {
                        Image(systemName: "arrow.uturn.backward.circle.fill").foregroundColor(theme.primary)
                        Text(msg).font(.mono(11)).foregroundColor(theme.text)
                        Spacer()
                        Button { history.lastUndoMessage = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless)
                            .foregroundColor(theme.dim)
                    }
                    .padding(12)
                    .neonPanel(theme)
                }

                if history.entries.isEmpty {
                    Text("Nenhuma missão ainda. Faça uma limpeza ou organize uma pasta!")
                        .font(.mono(12))
                        .foregroundColor(theme.dim)
                        .padding(.top, 20)
                }

                ForEach(history.entries) { entry in
                    HStack(spacing: 14) {
                        Image(systemName: entry.kind.symbol)
                            .font(.system(size: 20))
                            .foregroundColor(entry.undone ? theme.dim : theme.primary)
                            .frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.title)
                                    .font(.mono(12, .bold))
                                    .foregroundColor(theme.text)
                                Pill(entry.kind.label, color: theme.accent)
                                if entry.undone { Pill("desfeito", color: theme.dim) }
                            }
                            Text(entry.detail)
                                .font(.mono(10))
                                .foregroundColor(theme.dim)
                            Text(formatDate(entry.date))
                                .font(.mono(9))
                                .foregroundColor(theme.dim)
                        }
                        Spacer()
                        if entry.bytes > 0 {
                            Text(formatBytes(entry.bytes))
                                .font(.mono(14, .black))
                                .foregroundColor(theme.text)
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

                if !history.entries.isEmpty {
                    Button("Apagar histórico") { confirmClear = true }
                        .buttonStyle(NeonButtonStyle(color: theme.dim))
                }
            }
            .padding(26)
        }
        .alert("Apagar o histórico?", isPresented: $confirmClear) {
            Button("Cancelar", role: .cancel) {}
            Button("Apagar", role: .destructive) { history.clear() }
        } message: {
            Text("Só a lista é apagada. Depois disso, não dá mais para desfazer organizações antigas.")
        }
    }

    private func scoreBox(_ theme: Theme, _ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(value)
                .font(.mono(24, .black))
                .foregroundColor(theme.primary)
                .neonGlow(theme.primary, radius: 5)
            Text(title)
                .font(.mono(9, .bold))
                .foregroundColor(theme.dim)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme)
    }
}

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var background: BackgroundService
    @EnvironmentObject var achievements: AchievementStore
    @EnvironmentObject var startup: StartupStore
    @State private var chiptune = ChiptunePlayer.shared.enabled
    @State private var voice = MascotVoice.shared.enabled
    @State private var voiceMode = MascotVoice.shared.mode

    private var voiceSample: String {
        voiceMode == .jarvis
            ? "Olá, Micael. Sistemas verificados. Estou de olho no seu Mac."
            : "Oi, Micael! Robô pronto. Bora caçar lixo?"
    }

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(theme: theme, title: "Ajustes", subtitle: "Segurança, aparência e pastas protegidas", symbol: "slider.horizontal.3")

                section(theme, "MODO SEGURO") {
                    Toggle(isOn: $app.safeMode) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Coisas pessoais vão para a Lixeira primeiro")
                                .font(.mono(13, .bold))
                                .foregroundColor(theme.text)
                            Text("Ligado: mídias do WhatsApp e do Telegram vão para a Lixeira e podem ser recuperadas até você esvaziá-la. Instaladores, apps e backups sempre vão para a Lixeira. Caches, logs e temporários são apagados direto, para liberar espaço de verdade (o Mac recria esses arquivos).")
                                .font(.mono(10))
                                .foregroundColor(theme.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(.switch)
                }

                section(theme, "PASTAS PROTEGIDAS") {
                    Text("O TurboClean nunca limpa, organiza ou mexe em nada dentro destas pastas.")
                        .font(.mono(10))
                        .foregroundColor(theme.dim)
                    if app.protectedFolders.isEmpty {
                        Text("Nenhuma pasta protegida ainda.")
                            .font(.mono(11))
                            .foregroundColor(theme.text)
                    }
                    ForEach(app.protectedFolders, id: \.self) { path in
                        HStack {
                            Image(systemName: "lock.fill").foregroundColor(theme.primary)
                            Text((path as NSString).abbreviatingWithTildeInPath)
                                .font(.mono(11))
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

                section(theme, "APARÊNCIA") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(ThemeKind.allCases) { kind in
                            SkinTile(kind: kind, current: app.themeKind == kind, locked: !achievements.isUnlocked(kind)) {
                                SoundFX.shared.play(.whoosh)
                                app.themeKind = kind
                            }
                        }
                    }
                    Button("Ver o tour de boas-vindas de novo") {
                        app.showTour = true
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                    Toggle(isOn: $app.bootEnabled) {
                        Text("Mostrar a tela de boot ao abrir")
                            .font(.mono(12))
                            .foregroundColor(theme.text)
                    }
                    .toggleStyle(.switch)
                }

                section(theme, "EFEITOS SONOROS") {
                    SoundSettings(theme: theme)
                    Toggle(isOn: $chiptune) {
                        Label("Música chiptune de fundo", systemImage: "music.note")
                            .font(.mono(12)).foregroundColor(theme.text)
                    }
                    .toggleStyle(.switch)
                    .onChange(of: chiptune) { v in ChiptunePlayer.shared.enabled = v }
                    Toggle(isOn: $voice) {
                        Label("Robô falante (dicas em voz)", systemImage: "person.wave.2.fill")
                            .font(.mono(12)).foregroundColor(theme.text)
                    }
                    .toggleStyle(.switch)
                    .onChange(of: voice) { v in
                        MascotVoice.shared.enabled = v
                        if v { MascotVoice.shared.say(voiceSample) }
                    }
                    HStack(spacing: 10) {
                        Picker("", selection: $voiceMode) {
                            ForEach(VoiceMode.allCases) { m in
                                Label(m.label, systemImage: m.symbol).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 360)
                        .onChange(of: voiceMode) { m in
                            MascotVoice.shared.mode = m
                            MascotVoice.shared.say(voiceSample, force: true)
                        }
                        Button {
                            MascotVoice.shared.say(voiceSample, force: true)
                        } label: { Label("Ouvir", systemImage: "play.fill") }
                        .buttonStyle(NeonButtonStyle(color: theme.primary))
                    }
                    if MascotVoice.shared.onlyBasicVoice {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.circle.fill").foregroundColor(theme.secondary)
                            Text("Para uma voz bem mais natural, baixe a voz Premium em português (grátis).")
                                .font(.mono(10)).foregroundColor(theme.text)
                            HelpButton(theme: theme, text: "Ajustes do Sistema → Acessibilidade → Conteúdo Falado → Voz do Sistema → Gerenciar Vozes… → Português (Brasil) → marque Felipe ou Luciana (Premium ou Melhorada). Depois volte aqui e clique em Ouvir. O TurboClean usa sozinho a melhor voz instalada.")
                            Button("Abrir") { MascotVoice.shared.openVoiceDownloads() }
                                .buttonStyle(NeonButtonStyle(color: theme.secondary))
                        }
                    }
                }

                section(theme, "PILOTO AUTOMÁTICO") {
                    HStack {
                        Toggle(isOn: $background.autoCleanEnabled) {
                            Label("Limpar sozinho quando o disco ficar cheio", systemImage: "bolt.badge.automatic.fill")
                                .font(.mono(12)).foregroundColor(theme.text)
                        }
                        .toggleStyle(.switch)
                        HelpButton(theme: theme, text: "A cada 5 minutos, em segundo plano, o TurboClean confere o espaço livre do disco do Mac. Se ficar abaixo do limite, ele apaga só o que o Mac recria sozinho: caches, registros e temporários. Nunca mexe em documentos, fotos ou WhatsApp. Faz isso no máximo a cada 6 horas e avisa com uma notificação. Para funcionar com a janela fechada, deixe o TurboClean aberto (o raio na barra de cima) e ligue “Abrir ao ligar o Mac”.")
                    }
                    HStack(spacing: 10) {
                        Image(systemName: "gauge.with.dots.needle.33percent").foregroundColor(theme.primary)
                        Slider(value: $background.thresholdGB, in: 2...50, step: 1)
                            .frame(maxWidth: 260)
                        SevenSegmentText(text: "\(Int(background.thresholdGB))", color: theme.primary, height: 18)
                        Text("GB").font(.mono(11, .bold)).foregroundColor(theme.primary)
                    }
                    .disabled(!background.autoCleanEnabled)
                    Toggle(isOn: $background.autoCleanTrash) {
                        Label("Esvaziar a Lixeira também (definitivo)", systemImage: "trash.fill")
                            .font(.mono(12)).foregroundColor(theme.text)
                    }
                    .toggleStyle(.switch)
                    .disabled(!background.autoCleanEnabled)
                    Toggle(isOn: Binding(get: { startup.launchAtLogin }, set: { startup.setLaunchAtLogin($0) })) {
                        Label("Abrir o TurboClean ao ligar o Mac", systemImage: "power")
                            .font(.mono(12)).foregroundColor(theme.text)
                    }
                    .toggleStyle(.switch)
                    if let msg = background.lastMessage {
                        Text(msg).font(.mono(10)).foregroundColor(theme.dim)
                    }
                }

                section(theme, "PERMISSÕES") {
                    Text("Para limpar a Lixeira, o macOS pede “Acesso Total ao Disco”. É opcional: sem ela, o resto funciona.")
                        .font(.mono(10))
                        .foregroundColor(theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Abrir Acesso Total ao Disco") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.accent))
                }

                Text("TURBOCLEAN v1.2 • feito sob medida para o Micael")
                    .font(.mono(9))
                    .foregroundColor(theme.dim)
            }
            .padding(26)
        }
    }

    private func section<Content: View>(_ theme: Theme, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.mono(12, .bold))
                .foregroundColor(theme.secondary)
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme, glow: false)
    }
}


struct SoundSettings: View {
    let theme: Theme
    @State private var enabled = SoundFX.shared.enabled
    @State private var volume = Double(SoundFX.shared.volume)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $enabled) {
                Text("Sons 8-bit (boot, cliques, varredura, laser e fanfarra)")
                    .font(.mono(12))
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
                .frame(maxWidth: 280)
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
