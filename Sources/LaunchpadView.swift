import SwiftUI
import AppKit

// MARK: - Peças do visual "tecnológico vintage"

/// Painel de console antigo: moldura com chanfro, parafusos nos cantos e brilho suave.
struct VintagePanel: ViewModifier {
    let theme: Theme
    var color: Color? = nil
    var lit = false

    func body(content: Content) -> some View {
        let c = color ?? theme.primary
        return content
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [theme.panel.opacity(1), theme.background.opacity(0.95)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                // Chanfro: luz em cima, sombra embaixo
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.16), Color.black.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .inset(by: 4)
                    .stroke(c.opacity(lit ? 0.85 : 0.35), lineWidth: lit ? 2 : 1)
            )
            .overlay(Screws(theme: theme).padding(9))
            .shadow(color: lit ? c.opacity(0.55) : Color.black.opacity(0.5), radius: lit ? 16 : 8, y: lit ? 0 : 4)
    }
}

extension View {
    func vintagePanel(_ theme: Theme, color: Color? = nil, lit: Bool = false) -> some View {
        modifier(VintagePanel(theme: theme, color: color, lit: lit))
    }
}

/// Parafusinhos nos 4 cantos.
struct Screws: View {
    let theme: Theme
    var body: some View {
        VStack {
            HStack { screw; Spacer(); screw }
            Spacer()
            HStack { screw; Spacer(); screw }
        }
        .allowsHitTesting(false)
    }
    private var screw: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [theme.dim.opacity(0.9), theme.dim.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Rectangle().fill(theme.background.opacity(0.8)).frame(width: 5, height: 1.2).rotationEffect(.degrees(35))
        }
        .frame(width: 7, height: 7)
    }
}

/// Tecla de máquina antiga com o atalho.
struct Keycap: View {
    let theme: Theme
    let label: String
    var body: some View {
        Text(label)
            .font(.mono(11, .black))
            .foregroundColor(theme.text)
            .frame(minWidth: 22, minHeight: 22)
            .padding(.horizontal, 3)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(LinearGradient(colors: [theme.dim.opacity(0.55), theme.panel], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.5), lineWidth: 1))
            .shadow(color: .black.opacity(0.6), radius: 0, y: 2)
    }
}

/// Luz de painel (LED).
struct PanelLED: View {
    let color: Color
    var on = true
    var body: some View {
        Circle()
            .fill(on ? color : color.opacity(0.2))
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 1))
            .shadow(color: on ? color : .clear, radius: 5)
    }
}

/// Ícone grande dentro de uma "telinha de tubo".
struct CRTIcon: View {
    let theme: Theme
    let symbol: String
    let color: Color
    var size: CGFloat = 86
    var lit = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(RadialGradient(colors: [color.opacity(lit ? 0.42 : 0.26), theme.background], center: .center, startRadius: 2, endRadius: size * 0.7))
            ScanlinesOverlay().clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)).opacity(0.6)
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundColor(color)
                .shadow(color: color.opacity(0.9), radius: lit ? 12 : 6)
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .stroke(LinearGradient(colors: [Color.black.opacity(0.7), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 3)
        }
        .frame(width: size, height: size)
    }
}

/// Botão grande de ferramenta (ícone, nome e uma frase).
struct VintageTile: View {
    let theme: Theme
    let number: Int
    let title: String
    let subtitle: String
    let symbol: String
    let color: Color
    var badge: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button {
            SoundFX.shared.play(.click)
            action()
        } label: {
            VStack(spacing: 12) {
                CRTIcon(theme: theme, symbol: symbol, color: color, lit: hover)
                Text(title)
                    .font(.mono(17, .black))
                    .foregroundColor(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(theme.dim)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .top)
            }
            .padding(.top, 22).padding(.bottom, 14).padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .vintagePanel(theme, color: color, lit: hover)
            .overlay(alignment: .topLeading) { Keycap(theme: theme, label: "\(number)").padding(14) }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 6) {
                    if let badge {
                        Text(badge).font(.mono(9, .black)).foregroundColor(theme.background)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(color))
                    }
                    PanelLED(color: color, on: hover || badge != nil)
                }
                .padding(16)
            }
            .scaleEffect(hover ? 1.03 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .onHover { h in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) { hover = h }
            if h { SoundFX.shared.play(.hover, minInterval: 0.08) }
        }
        .help("\(title): \(subtitle) (tecla \(number))")
    }
}

// MARK: - Tela inicial

struct LaunchpadView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @ObservedObject private var updater = UpdateManager.shared
    @ObservedObject private var ai = GeminiAI.shared
    @AppStorage("lightEffects") private var calmMode = false

    private var junk: Int64? {
        cleaner.scannedVolumeID == app.selectedVolume?.id && !cleaner.isScanning && !cleaner.results.isEmpty ? cleaner.totalSize : nil
    }

    var body: some View {
        let theme = app.theme
        let volume = app.selectedVolume
        let score = healthScore(volume: volume, junk: junk)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(theme)

                // Console de status: nota, próximo passo e robô
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 14) {
                        SpeedometerGauge(theme: theme, value: score, label: healthLabel(score))
                            .frame(width: 240, height: 205)
                        if let v = volume {
                            Text("\(formatBytes(v.free)) livres")
                                .font(.mono(13, .black)).foregroundColor(theme.text)
                        }
                    }
                    .padding(16)
                    .vintagePanel(theme)

                    nextStep(theme)
                        .frame(maxWidth: .infinity)
                }

                HStack {
                    Text("FERRAMENTAS PRINCIPAIS")
                        .font(.mono(12, .black)).foregroundColor(theme.dim)
                    Rectangle().fill(theme.dim.opacity(0.3)).frame(height: 1)
                    Text("atalho: teclas 1 a 9").font(.mono(10)).foregroundColor(theme.dim)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 215), spacing: 16)], spacing: 16) {
                    VintageTile(theme: theme, number: 1, title: "LIMPAR", subtitle: "Acha o lixo e você escolhe o que sai", symbol: "sparkles", color: theme.primary,
                                badge: junk.flatMap { $0 > 500_000_000 ? formatBytes($0) : nil }) {
                        app.section = .clean
                        if cleaner.results.isEmpty && !cleaner.isBusy {
                            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                        }
                    }
                    VintageTile(theme: theme, number: 2, title: "TURBO", subtitle: "Limpeza segura com um botão só", symbol: "bolt.fill", color: theme.secondary) {
                        withAnimation { app.showTurbo = true }
                    }
                    VintageTile(theme: theme, number: 3, title: "ROBÔ IA", subtitle: "Pergunte qualquer coisa sobre o Mac", symbol: "brain.head.profile", color: theme.accent,
                                badge: ai.hasKey ? nil : "CONFIGURAR") {
                        app.section = .assistant
                    }
                    VintageTile(theme: theme, number: 4, title: "ORGANIZAR", subtitle: "Arruma pastas bagunçadas, com desfazer", symbol: "folder.badge.gearshape", color: theme.secondary) {
                        app.section = .organizer
                    }
                    VintageTile(theme: theme, number: 5, title: "ARQUIVOS GRANDES", subtitle: "O que mais ocupa espaço e as cópias", symbol: "doc.on.doc.fill", color: theme.primary) {
                        app.section = .large
                    }
                    VintageTile(theme: theme, number: 6, title: "DESINSTALAR", subtitle: "Tira o app e os restos escondidos", symbol: "xmark.app.fill", color: theme.danger) {
                        app.section = .uninstaller
                    }
                    VintageTile(theme: theme, number: 7, title: "DESEMPENHO", subtitle: "Processador, memória e o que pesa", symbol: "waveform.path.ecg", color: theme.secondary) {
                        app.section = .monitor
                    }
                    VintageTile(theme: theme, number: 8, title: "INICIALIZAÇÃO", subtitle: "O que liga sozinho com o Mac", symbol: "power", color: theme.accent) {
                        app.section = .startup
                    }
                    VintageTile(theme: theme, number: 9, title: "TODAS", subtitle: "Central de comando com tudo", symbol: "square.grid.3x3.fill", color: theme.dim) {
                        app.section = .dashboard
                    }
                }
            }
            .padding(26)
            .frame(maxWidth: 1300)
            .frame(maxWidth: .infinity)
        }
    }

    private func header(_ theme: Theme) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                (Text("TURBO").foregroundColor(theme.primary) + Text("CLEAN").foregroundColor(theme.secondary))
                    .font(.mono(34, .black))
                    .shadow(color: theme.primary.opacity(0.6), radius: 6)
                HStack(spacing: 8) {
                    Text("MODELO \(updater.currentVersion)")
                        .font(.mono(10, .black)).foregroundColor(theme.background)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 3).fill(theme.accent))
                    Text(greeting).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
                }
            }
            Spacer()
            Toggle(isOn: $calmMode) {
                Label("Modo calmo", systemImage: "leaf.fill")
                    .font(.mono(12, .bold)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .help("Menos animação, brilho e movimento na tela. Bom para dias de cabeça cheia.")
            Button { app.section = .settings } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 20, weight: .bold))
            }
            .buttonStyle(NeonButtonStyle(color: theme.dim))
            .help("Ajustes")
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return "Bom dia, Micael! Uma coisa de cada vez."
        case 12..<18: return "Boa tarde, Micael! Bora deixar o Mac leve?"
        default: return "Boa noite, Micael! Tudo sob controle por aqui."
        }
    }

    // MARK: Próximo passo (um só, para não sobrecarregar)

    private struct Step {
        let symbol: String
        let title: String
        let text: String
        let button: String
        let color: Color
        let mood: MascotMood
        let action: () -> Void
    }

    private func step(_ theme: Theme) -> Step {
        if updater.updateAvailable {
            return Step(symbol: "arrow.down.circle.fill", title: "Tem versão nova!", text: "Um clique e eu me atualizo sozinho.", button: "Bora dar um upgrade!", color: theme.secondary, mood: .happy) {
                updater.showSheet = true
            }
        }
        if cleaner.isScanning {
            return Step(symbol: "magnifyingglass", title: "Procurando lixo…", text: "Pode respirar. Eu aviso quando terminar.", button: "Ver a análise", color: theme.primary, mood: .eating) {
                app.section = .clean
            }
        }
        if let v = app.selectedVolume, v.freeFraction < 0.15 {
            return Step(symbol: "exclamationmark.triangle.fill", title: "Disco quase cheio", text: "Só \(formatBytes(v.free)) livres. Vamos liberar espaço?", button: "Limpar agora", color: theme.danger, mood: .worried) {
                app.section = .clean
                cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
            }
        }
        if let j = junk {
            if j > 1_000_000_000 {
                return Step(symbol: "trash.fill", title: "Achei \(formatBytes(j)) de lixo", text: "Você revisa antes. Nada pessoal sai sem você ver.", button: "Revisar e limpar", color: theme.primary, mood: .worried) {
                    app.section = .clean
                }
            }
            return Step(symbol: "checkmark.seal.fill", title: "Mac limpinho!", text: "Que tal arrumar a pasta Downloads?", button: "Organizar", color: theme.secondary, mood: .happy) {
                app.section = .organizer
            }
        }
        return Step(symbol: "play.fill", title: "Comece por aqui", text: "Uma análise rápida (1 minutinho) e eu digo o que fazer.", button: "Analisar o Mac", color: theme.primary, mood: .idle) {
            app.section = .clean
            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
        }
    }

    private func nextStep(_ theme: Theme) -> some View {
        let s = step(theme)
        return HStack(spacing: 18) {
            Button {
                MascotVoice.shared.say("\(s.title). \(s.text)", force: true)
            } label: {
                RobotSprite(theme: theme, mood: s.mood, size: 110)
                    .frame(width: 110, height: 110)
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .help("Clique no robô para ele falar")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    PanelLED(color: s.color)
                    Text("PRÓXIMO PASSO").font(.mono(11, .black)).foregroundColor(theme.dim)
                }
                Label(s.title, systemImage: s.symbol)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundColor(s.color)
                Text(s.text)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundColor(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Button(s.button) { s.action() }
                    .buttonStyle(NeonButtonStyle(color: s.color, prominent: true, big: true))
                    .disabled(cleaner.isCleaning)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxHeight: .infinity)
        .vintagePanel(theme, color: s.color, lit: true)
    }
}

// MARK: - Banner flutuante de atualização (todas as telas)

struct UpdateFloatingBanner: View {
    let theme: Theme
    @ObservedObject private var updater = UpdateManager.shared

    var body: some View {
        VStack {
            UpdateBanner(theme: theme)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.leading, RootView.collapsedWidth)
        .opacity(updater.showSheet ? 0 : 1)
    }
}
