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
                    HStack(spacing: 12) {
                        ForEach(ThemeKind.allCases) { kind in
                            let t = Theme.make(kind)
                            Button {
                                app.themeKind = kind
                            } label: {
                                VStack(spacing: 8) {
                                    HStack(spacing: 4) {
                                        Circle().fill(t.primary).frame(width: 14, height: 14)
                                        Circle().fill(t.secondary).frame(width: 14, height: 14)
                                        Circle().fill(t.accent).frame(width: 14, height: 14)
                                    }
                                    Text(kind.label)
                                        .font(.mono(11, .bold))
                                        .foregroundColor(t.text)
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity)
                                .background(RoundedRectangle(cornerRadius: 10).fill(t.background))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(t.primary, lineWidth: app.themeKind == kind ? 2.5 : 0.5))
                                .shadow(color: app.themeKind == kind ? t.primary.opacity(0.8) : .clear, radius: 8)
                            }
                            .buttonStyle(.plain)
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
