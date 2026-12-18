import SwiftUI
import AppKit

// MARK: - Nova Logo Arcade Vintage

/// Emblema da nova logo do TurboClean (usa o ícone real do app quando disponível, com fallback vetorial vintage).
struct TurboLogoBadge: View {
    let theme: Theme
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            if let img = NSApp.applicationIconImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(LinearGradient(colors: [theme.panel, theme.background], startPoint: .top, endPoint: .bottom))
                Circle()
                    .stroke(theme.primary, lineWidth: max(2, size * 0.06))
                    .padding(size * 0.16)
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.48, weight: .black))
                    .foregroundColor(theme.secondary)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .stroke(theme.primary.opacity(0.45), lineWidth: 1.2)
        )
        .shadow(color: theme.primary.opacity(0.4), radius: 8)
    }
}

// MARK: - Peças do visual "Arcade Vintage" refinado

/// Painel de console antigo: moldura com chanfro, parafusos sutis nos cantos e brilho suave.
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
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.14), Color.black.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 1.8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .inset(by: 3.5)
                    .stroke(c.opacity(lit ? 0.8 : 0.28), lineWidth: lit ? 1.8 : 1)
            )
            .overlay(Screws(theme: theme).padding(9))
            .shadow(color: lit ? c.opacity(0.42) : Color.black.opacity(0.4), radius: lit ? 14 : 6, y: lit ? 0 : 3)
    }
}

extension View {
    func vintagePanel(_ theme: Theme, color: Color? = nil, lit: Bool = false) -> some View {
        modifier(VintagePanel(theme: theme, color: color, lit: lit))
    }
}

/// Parafusinhos sutis nos 4 cantos.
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
            Circle().fill(LinearGradient(colors: [theme.dim.opacity(0.75), theme.dim.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Rectangle().fill(theme.background.opacity(0.75)).frame(width: 4.5, height: 1).rotationEffect(.degrees(35))
        }
        .frame(width: 6, height: 6)
    }
}

/// Tecla de máquina antiga com o atalho.
struct Keycap: View {
    let theme: Theme
    let label: String
    var body: some View {
        Text(label)
            .font(.arcade(10, .heavy))
            .foregroundColor(theme.dim)
            .frame(minWidth: 20, minHeight: 20)
            .padding(.horizontal, 3)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(colors: [theme.dim.opacity(0.32), theme.panel], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.45), lineWidth: 1))
    }
}

/// Luz de painel (LED).
struct PanelLED: View {
    let color: Color
    var on = true
    var body: some View {
        Circle()
            .fill(on ? color : color.opacity(0.2))
            .frame(width: 8, height: 8)
            .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 1))
            .shadow(color: on ? color : .clear, radius: 5)
    }
}

/// Ícone dentro de uma "telinha de tubo" vintage.
struct CRTIcon: View {
    let theme: Theme
    let symbol: String
    let color: Color
    var size: CGFloat = 68
    var lit = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(RadialGradient(colors: [color.opacity(lit ? 0.38 : 0.22), theme.background], center: .center, startRadius: 2, endRadius: size * 0.72))
            ScanlinesOverlay().clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)).opacity(0.45)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundColor(color)
                .shadow(color: color.opacity(0.85), radius: lit ? 12 : 5)
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .stroke(LinearGradient(colors: [Color.black.opacity(0.65), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
        }
        .frame(width: size, height: size)
    }
}

/// Caixinha sutil de ferramenta secundária: só ícone + título curto + botão "?" de dúvida (zero poluição de texto).
struct VintageTile: View {
    let theme: Theme
    let number: Int
    let title: String
    let helpText: String
    let symbol: String
    let color: Color
    var badge: String? = nil
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                SoundFX.shared.play(.click)
                action()
            } label: {
                VStack(spacing: 10) {
                    CRTIcon(theme: theme, symbol: symbol, color: color, size: 58, lit: hover)
                    Text(title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.top, 22).padding(.bottom, 16).padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .vintagePanel(theme, color: color, lit: hover)
                .overlay(alignment: .topLeading) { Keycap(theme: theme, label: "\(number)").padding(12) }
                .scaleEffect(hover ? 1.025 : 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
            .onHover { h in
                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) { hover = h }
                if h { SoundFX.shared.play(.hover, minInterval: 0.08) }
            }

            // Botão "?" discreto no canto superior direito para tirar dúvidas sem poluir o card
            HStack(spacing: 6) {
                if let badge {
                    Text(badge)
                        .font(.arcade(9, .heavy))
                        .foregroundColor(theme.background)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(color))
                }
                HelpButton(theme: theme, text: helpText, compact: true)
            }
            .padding(11)
        }
    }
}

// MARK: - Tela Inicial v5.1 (Foco gigante em "Fazer a Limpeza" + resto sutil e limpo)

struct LaunchpadView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var monitor: MonitorStore
    @EnvironmentObject var advisor: PerformanceAdvisor
    @ObservedObject private var updater = UpdateManager.shared
    @AppStorage("lightEffects") private var calmMode = false
    @State private var heroHover = false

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

                // DESTAQUE PRINCIPAL: Botão / ícone GRANDÃO para "Fazer a Limpeza"
                heroCleanCard(theme, volume: volume, score: score)

                // Barra de status compacta e sutil (3 números em 1 linha, sem ocupar meia tela)
                compactStatusBar(theme, volume: volume, score: score)

                // Radar automático de performance (IA Gemini observa sozinha)
                AISuggestionsStrip()

                // Ferramentas secundárias mais sutis em grade limpa (só ícone + nome + "?")
                HStack(spacing: 8) {
                    Text("Outras ferramentas")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(theme.dim)
                    HelpButton(theme: theme, text: "Atalhos extras do TurboClean. Clique no '?' de qualquer caixinha se quiser lembrar o que ela faz.", compact: true)
                    Rectangle().fill(theme.dim.opacity(0.2)).frame(height: 1)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 14)], spacing: 14) {
                    VintageTile(
                        theme: theme, number: 2,
                        title: "Turbo",
                        helpText: "Limpeza rápida em 1 clique: fecha apps pesados que você escolher e limpa caches seguros.",
                        symbol: "bolt.fill", color: theme.secondary
                    ) {
                        withAnimation { app.showTurbo = true }
                    }

                    VintageTile(
                        theme: theme, number: 3,
                        title: "Pesados & Clones",
                        helpText: "Acha arquivos gigantes, cópias idênticas, fotos parecidas e arquivos repetidos entre HDs.",
                        symbol: "doc.on.doc.fill", color: theme.primary
                    ) {
                        app.section = .large
                    }

                    VintageTile(
                        theme: theme, number: 4,
                        title: "Organizar",
                        helpText: "Arruma pastas bagunçadas (como Downloads) separando por tipo, data ou assunto. Dá para desfazer.",
                        symbol: "folder.badge.gearshape", color: theme.secondary
                    ) {
                        app.section = .organizer
                    }

                    VintageTile(
                        theme: theme, number: 5,
                        title: "Mudança HD",
                        helpText: "Move pastas grandes do Mac para um HD externo com conferência automática de segurança.",
                        symbol: "shippingbox.fill", color: theme.accent
                    ) {
                        app.section = .move
                    }

                    VintageTile(
                        theme: theme, number: 6,
                        title: "Desinstalar",
                        helpText: "Remove aplicativos que você não usa junto com os restos escondidos que eles deixam para trás.",
                        symbol: "xmark.app.fill", color: theme.danger
                    ) {
                        app.section = .uninstaller
                    }

                    VintageTile(
                        theme: theme, number: 7,
                        title: "Desempenho",
                        helpText: "Mostra o que está pesando no seu Mac agora (memória e processador) com botão direto para fechar.",
                        symbol: "gauge.with.dots.needle.67percent", color: theme.secondary
                    ) {
                        app.section = .monitor
                    }

                    VintageTile(
                        theme: theme, number: 8,
                        title: "Manutenção",
                        helpText: "Reúne o que liga junto com o Mac, a saúde do disco, a Oficina e o Modo Mac Novo.",
                        symbol: "wrench.and.screwdriver.fill", color: theme.accent
                    ) {
                        app.section = .maintenance
                    }

                    VintageTile(
                        theme: theme, number: 9,
                        title: "Fliperama",
                        helpText: "Suas conquistas, missões diárias, baús de prêmios, skins e personalização do robô.",
                        symbol: "gamecontroller.fill", color: theme.primary
                    ) {
                        app.section = .arcade
                    }

                    VintageTile(
                        theme: theme, number: 0,
                        title: "OFFTime",
                        helpText: "Temporizador, ejeção segura de discos, Smart Finish, Blackout total e Smart Alert.",
                        symbol: "power.circle.fill", color: theme.secondary
                    ) {
                        app.section = .offtime
                    }
                }
            }
            .padding(26)
            .frame(maxWidth: 1220)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            monitor.sampleOnce()
            advisor.observe(forceAI: false)
        }
    }

    private func header(_ theme: Theme) -> some View {
        HStack(alignment: .center, spacing: 14) {
            TurboLogoBadge(theme: theme, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    (Text("Turbo").foregroundColor(theme.primary) + Text("Clean").foregroundColor(theme.secondary))
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                    Text("v\(updater.currentVersion)")
                        .font(.arcade(10, .bold)).foregroundColor(theme.background)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(theme.accent))
                }
                Text(greeting)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(theme.dim)
            }
            Spacer()
            Button {
                SoundFX.shared.play(.click)
                app.section = .assistant
            } label: {
                Label("Robô IA", systemImage: "brain.head.profile")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .buttonStyle(NeonButtonStyle(color: theme.accent))
            .help("Abrir o Robô IA para tirar dúvidas e diagnosticar seu Mac.")

            Toggle(isOn: $calmMode) {
                Label("Modo calmo", systemImage: "leaf.fill")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .help("Menos animação e brilho na tela.")

            Button {
                SoundFX.shared.play(.click)
                app.section = .settings
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .bold))
            }
            .buttonStyle(NeonButtonStyle(color: theme.dim))
            .help("Ajustes")
        }
    }

    /// Hero principal: ícone GIGANTE de "Fazer a Limpeza" como coração do aplicativo.
    private func heroCleanCard(_ theme: Theme, volume: VolumeInfo?, score: Double) -> some View {
        let heroColor: Color = (volume?.freeFraction ?? 1) < 0.15 ? theme.danger : theme.primary
        let statusLine: String = {
            if cleaner.isScanning { return "Analisando seu Mac agora…" }
            if let j = junk, j > 500_000_000 { return "\(formatBytes(j)) de lixo pronto para revisar e limpar" }
            if let v = volume { return "\(formatBytes(v.free)) livres no Mac · clique para analisar" }
            return "Clique para analisar e deixar o Mac leve"
        }()

        return Button {
            SoundFX.shared.play(.whoosh)
            app.section = .clean
            if cleaner.results.isEmpty && !cleaner.isBusy {
                cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
            }
        } label: {
            HStack(spacing: 24) {
                // Ícone GRANDÃO central de limpeza
                ZStack {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [heroColor.opacity(heroHover ? 0.48 : 0.30), theme.background],
                                center: .center,
                                startRadius: 6,
                                endRadius: 72
                            )
                        )
                    ScanlinesOverlay()
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .opacity(0.4)
                    Image(systemName: "sparkles")
                        .font(.system(size: 58, weight: .heavy))
                        .foregroundColor(heroColor)
                        .shadow(color: heroColor.opacity(0.95), radius: heroHover ? 18 : 10)
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(heroColor.opacity(heroHover ? 0.95 : 0.6), lineWidth: 2.5)
                }
                .frame(width: 118, height: 118)
                .scaleEffect(heroHover ? 1.04 : 1)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        PanelLED(color: heroColor, on: true)
                        Text("PRINCIPAL")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundColor(heroColor)
                        Keycap(theme: theme, label: "1")
                    }
                    Text("Fazer a Limpeza")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundColor(theme.text)
                    Text(statusLine)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundColor(theme.dim)
                }

                Spacer(minLength: 12)

                VStack(alignment: .trailing, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(junk != nil ? "Revisar e limpar" : "Bora limpar")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 20, weight: .bold))
                    }
                    .foregroundColor(Color.black)
                    .padding(.horizontal, 22).padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [heroColor, heroColor.opacity(0.82)], startPoint: .top, endPoint: .bottom))
                    )
                    .shadow(color: heroColor.opacity(0.65), radius: heroHover ? 16 : 10)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .vintagePanel(theme, color: heroColor, lit: true)
            .scaleEffect(heroHover ? 1.01 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("1", modifiers: [])
        .onHover { h in
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) { heroHover = h }
            if h { SoundFX.shared.play(.hover, minInterval: 0.08) }
        }
    }

    /// Barra compacta e discreta com os 3 indicadores essenciais.
    private func compactStatusBar(_ theme: Theme, volume: VolumeInfo?, score: Double) -> some View {
        let scoreColor: Color = score >= 85 ? theme.secondary : (score >= 65 ? theme.primary : theme.danger)
        return HStack(spacing: 12) {
            miniMetric(theme, symbol: "heart.fill", label: "Saúde", value: "\(Int(score))% · \(healthLabel(score))", color: scoreColor)
            if let v = volume {
                miniMetric(theme, symbol: "internaldrive.fill", label: "Espaço livre", value: formatBytes(v.free), color: v.freeFraction < 0.15 ? theme.danger : theme.primary)
            }
            miniMetric(theme, symbol: "memorychip", label: "Memória", value: "\(Int((monitor.memoryFraction * 100).rounded()))% · CPU \(Int(monitor.cpu))%", color: monitor.memoryFraction > 0.8 ? theme.danger : theme.secondary)
        }
    }

    private func miniMetric(_ theme: Theme, symbol: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(theme.dim)
                Text(value).font(.arcade(13, .bold)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.panel.opacity(0.65)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(color.opacity(0.25), lineWidth: 1))
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return "Bom dia, Micael! Uma coisa de cada vez."
        case 12..<18: return "Boa tarde, Micael! Tudo no seu devido lugar."
        default: return "Boa noite, Micael! Mac sob controle."
        }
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
