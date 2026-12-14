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
        .shadow(color: theme.primary.opacity(0.45), radius: 8)
    }
}

// MARK: - Peças do visual "Arcade Vintage"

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
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.16), Color.black.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .inset(by: 4)
                    .stroke(c.opacity(lit ? 0.85 : 0.35), lineWidth: lit ? 2 : 1)
            )
            .overlay(Screws(theme: theme).padding(9))
            .shadow(color: lit ? c.opacity(0.5) : Color.black.opacity(0.45), radius: lit ? 14 : 7, y: lit ? 0 : 4)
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
    var size: CGFloat = 74
    var lit = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(RadialGradient(colors: [color.opacity(lit ? 0.42 : 0.26), theme.background], center: .center, startRadius: 2, endRadius: size * 0.7))
            ScanlinesOverlay().clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)).opacity(0.6)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundColor(color)
                .shadow(color: color.opacity(0.9), radius: lit ? 12 : 6)
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .stroke(LinearGradient(colors: [Color.black.opacity(0.7), Color.white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 2.5)
        }
        .frame(width: size, height: size)
    }
}

/// Caixinha de ferramenta em grade: ícone grande, nome claro e 1 linha curta.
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
            VStack(spacing: 10) {
                CRTIcon(theme: theme, symbol: symbol, color: color, size: 72, lit: hover)
                Text(title)
                    .font(.mono(15, .black))
                    .foregroundColor(theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(theme.dim)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.top, 20).padding(.bottom, 16).padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .vintagePanel(theme, color: color, lit: hover)
            .overlay(alignment: .topLeading) { Keycap(theme: theme, label: "\(number)").padding(13) }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 6) {
                    if let badge {
                        Text(badge).font(.mono(9, .black)).foregroundColor(theme.background)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(color))
                    }
                    PanelLED(color: color, on: hover || badge != nil)
                }
                .padding(14)
            }
            .scaleEffect(hover ? 1.025 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .onHover { h in
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) { hover = h }
            if h { SoundFX.shared.play(.hover, minInterval: 0.08) }
        }
        .help("\(title) — \(subtitle) (tecla \(number))")
    }
}

// MARK: - Tela Inicial Unificada (v5.0: limpa, em grade, foco para TDAH)

struct LaunchpadView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var monitor: MonitorStore
    @EnvironmentObject var advisor: PerformanceAdvisor
    @ObservedObject private var updater = UpdateManager.shared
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

                // Bloco 1: Saúde do Mac em 1 olhar (3 caixinhas em grade)
                statusGrid(theme, volume: volume, score: score)

                // Bloco 2: Radar automático de performance (IA Gemini observa sozinha)
                AISuggestionsStrip()

                // Bloco 3: Grade principal de ferramentas (8 caixinhas limpas, teclas 1 a 8)
                HStack(spacing: 10) {
                    PanelLED(color: theme.primary, on: true)
                    Text("FERRAMENTAS")
                        .font(.mono(11, .black)).foregroundColor(theme.dim)
                    Rectangle().fill(theme.dim.opacity(0.25)).frame(height: 1)
                    Text("teclas 1 a 8").font(.mono(10)).foregroundColor(theme.dim)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                    VintageTile(
                        theme: theme, number: 1,
                        title: "LIMPEZA", subtitle: "Tira lixo e caches",
                        symbol: "sparkles", color: theme.primary,
                        badge: junk.flatMap { $0 > 500_000_000 ? formatBytes($0) : nil }
                    ) {
                        app.section = .clean
                        if cleaner.results.isEmpty && !cleaner.isBusy {
                            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                        }
                    }

                    VintageTile(
                        theme: theme, number: 2,
                        title: "TURBO", subtitle: "Alívio em 1 clique",
                        symbol: "bolt.fill", color: theme.secondary
                    ) {
                        withAnimation { app.showTurbo = true }
                    }

                    VintageTile(
                        theme: theme, number: 3,
                        title: "PESADOS & CLONES", subtitle: "Grandes, cópias e fotos",
                        symbol: "doc.on.doc.fill", color: theme.primary
                    ) {
                        app.section = .large
                    }

                    VintageTile(
                        theme: theme, number: 4,
                        title: "ORGANIZAR", subtitle: "Arruma pastas soltas",
                        symbol: "folder.badge.gearshape", color: theme.secondary
                    ) {
                        app.section = .organizer
                    }

                    VintageTile(
                        theme: theme, number: 5,
                        title: "MUDANÇA HD", subtitle: "Move pastas pro HD",
                        symbol: "shippingbox.fill", color: theme.accent
                    ) {
                        app.section = .move
                    }

                    VintageTile(
                        theme: theme, number: 6,
                        title: "DESINSTALAR", subtitle: "Remove apps e restos",
                        symbol: "xmark.app.fill", color: theme.danger
                    ) {
                        app.section = .uninstaller
                    }

                    VintageTile(
                        theme: theme, number: 7,
                        title: "DESEMPENHO", subtitle: "O que pesa agora",
                        symbol: "gauge.with.dots.needle.67percent", color: theme.secondary
                    ) {
                        app.section = .monitor
                    }

                    VintageTile(
                        theme: theme, number: 8,
                        title: "MANUTENÇÃO", subtitle: "Início, disco e oficina",
                        symbol: "wrench.and.screwdriver.fill", color: theme.accent
                    ) {
                        app.section = .maintenance
                    }
                }
            }
            .padding(26)
            .frame(maxWidth: 1280)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            monitor.sampleOnce()
            advisor.observe(forceAI: false)
        }
    }

    private func header(_ theme: Theme) -> some View {
        HStack(alignment: .center, spacing: 14) {
            TurboLogoBadge(theme: theme, size: 54)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    (Text("TURBO").foregroundColor(theme.primary) + Text("CLEAN").foregroundColor(theme.secondary))
                        .font(.mono(30, .black))
                        .shadow(color: theme.primary.opacity(0.5), radius: 6)
                    Text("v\(updater.currentVersion)")
                        .font(.mono(10, .black)).foregroundColor(theme.background)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(theme.accent))
                }
                Text(greeting)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(theme.dim)
            }
            Spacer()
            Toggle(isOn: $calmMode) {
                Label("Modo calmo", systemImage: "leaf.fill")
                    .font(.mono(11, .bold)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            .help("Menos animação e brilho na tela.")

            Button {
                SoundFX.shared.play(.click)
                app.section = .settings
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .bold))
            }
            .buttonStyle(NeonButtonStyle(color: theme.dim))
            .help("Ajustes")
        }
    }

    private func statusGrid(_ theme: Theme, volume: VolumeInfo?, score: Double) -> some View {
        let scoreColor: Color = score >= 85 ? theme.secondary : (score >= 65 ? theme.primary : theme.danger)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
            // Card 1: Saúde
            HStack(spacing: 14) {
                CRTIcon(theme: theme, symbol: "heart.fill", color: scoreColor, size: 52, lit: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("SAÚDE DO MAC").font(.mono(10, .bold)).foregroundColor(theme.dim)
                    Text("\(Int(score))% · \(healthLabel(score))")
                        .font(.mono(15, .black)).foregroundColor(scoreColor).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .vintagePanel(theme, color: scoreColor, lit: true)

            // Card 2: Disco livre
            HStack(spacing: 14) {
                let freeFrac = volume?.freeFraction ?? 1
                let diskColor = freeFrac < 0.15 ? theme.danger : theme.primary
                CRTIcon(theme: theme, symbol: "internaldrive.fill", color: diskColor, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("ESPAÇO LIVRE").font(.mono(10, .bold)).foregroundColor(theme.dim)
                    if let v = volume {
                        Text(formatBytes(v.free))
                            .font(.mono(18, .black)).foregroundColor(theme.text)
                        Text("de \(formatBytes(v.total))")
                            .font(.mono(10)).foregroundColor(theme.dim)
                    } else {
                        Text("—").font(.mono(18, .black)).foregroundColor(theme.text)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .vintagePanel(theme, color: theme.primary)

            // Card 3: Memória agora
            HStack(spacing: 14) {
                let memColor = monitor.memoryFraction > 0.8 ? theme.danger : theme.secondary
                CRTIcon(theme: theme, symbol: "memorychip", color: memColor, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("MEMÓRIA AGORA").font(.mono(10, .bold)).foregroundColor(theme.dim)
                    Text("\(Int((monitor.memoryFraction * 100).rounded()))% em uso")
                        .font(.mono(17, .black)).foregroundColor(theme.text)
                    Text("CPU \(Int(monitor.cpu))%")
                        .font(.mono(10)).foregroundColor(theme.dim)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .vintagePanel(theme, color: theme.secondary)
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return "Bom dia, Micael! Uma coisa de cada vez."
        case 12..<18: return "Boa tarde, Micael! Tudo organizado no seu lugar."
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
