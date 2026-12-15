import SwiftUI
import AppKit

/// Nota de 0 a 100: espaço livre (60%) + pouco lixo (40%).
func healthScore(volume: VolumeInfo?, junk: Int64?) -> Double {
    guard let volume = volume else { return 0 }
    let freeScore = min(1, volume.freeFraction / 0.30)
    let junkScore: Double
    if let junk = junk {
        junkScore = max(0, 1 - Double(junk) / Double(10 * 1_073_741_824))
    } else {
        junkScore = 0.5
    }
    return (freeScore * 60 + junkScore * 40).rounded()
}

func healthLabel(_ score: Double) -> String {
    switch score {
    case 85...: return "TURBINADO"
    case 65..<85: return "BOM"
    case 40..<65: return "PRECISA DE UMA LIMPEZA"
    default: return "PESADO"
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @State private var sidebarOpen = false
    @State private var appActive = true
    @AppStorage("lightEffects") private var lightEffects = false
    @ObservedObject private var updater = UpdateManager.shared

    static let collapsedWidth: CGFloat = 72

    var body: some View {
        let theme = app.theme
        ZStack(alignment: .leading) {
            theme.background.ignoresSafeArea()
            Group {
                // Desempenho: o fundo só anima com o app em primeiro plano e no modo de efeitos completo.
                if lightEffects || !appActive {
                    SynthwaveBackground(theme: theme).opacity(0.3)
                } else {
                    LiveBackground(theme: theme, kind: app.themeKind).opacity(0.45)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.collapsedWidth + 1)
                ZStack {
                    Group {
                        switch app.section {
                        case .home: LaunchpadView()
                        case .clean: CleanView()
                        case .large: LargeFilesView()
                        case .organizer: OrganizerView()
                        case .move: MoveToDriveView()
                        case .uninstaller: UninstallerView()
                        case .monitor: MonitorView()
                        case .maintenance: MaintenanceHubView()
                        case .arcade: ArcadeView()
                        case .history: HistoryView()
                        case .settings: SettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !lightEffects {
                        PixelTransition(theme: theme, trigger: AnyHashable(app.section))
                    }
                }
            }
            // Menu lateral estilo nave: só ícones, abre ao passar o mouse.
            HStack(spacing: 0) {
                SidebarView(expanded: sidebarOpen)
                    .frame(width: sidebarOpen ? 232 : Self.collapsedWidth)
                Rectangle()
                    .fill(theme.primary.opacity(0.35))
                    .frame(width: 1)
                    .neonGlow(theme.primary, radius: 4)
            }
            .shadow(color: .black.opacity(sidebarOpen ? 0.6 : 0), radius: 20)
            .onHover { inside in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { sidebarOpen = inside }
            }
            if cleaner.isCleaning {
                CleaningOverlay()
                    .transition(.opacity)
            }
            ScanlinesOverlay().ignoresSafeArea().allowsHitTesting(false)
            if app.themeKind == .crt {
                CRTOverlay().ignoresSafeArea().allowsHitTesting(false)
            }
            UpdateFloatingBanner(theme: theme)
            AchievementToastView()
            HUDOverlay(theme: theme)
            ChestOverlay()
            RecordBannerOverlay()
            if app.showTurbo {
                TurboOneButtonView()
                    .transition(.opacity)
            }
            if app.showCockpit {
                CockpitView()
                    .transition(.opacity)
            }
            if app.showTour && !app.showBoot {
                TourView()
                    .transition(.opacity)
            }
            if cleaner.showCelebration, let report = cleaner.lastReport {
                CelebrationView(report: report) { cleaner.showCelebration = false }
                    .transition(.opacity)
            }
            if updater.showSheet {
                UpdateSheet(theme: theme)
                    .transition(.opacity)
            }
            if app.showBoot {
                BootView { withAnimation(.easeOut(duration: 0.3)) { app.showBoot = false } }
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .preferredColorScheme(.dark)
        .tint(theme.primary)
        .onAppear { updateDock() }
        .onChange(of: app.section) { section in GameStore.shared.event(.visit(section)) }
        .onChange(of: cleaner.totalSize) { _ in updateDock() }
        .onChange(of: cleaner.isCleaning) { cleaning in
            updateDock()
            if !cleaning { DockIcon.clearProgress() }
        }
        .onChange(of: cleaner.cleanProgress) { p in
            if cleaner.isCleaning { DockIcon.showProgress(p) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            cleaner.refreshAccess()
            appActive = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in appActive = false }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.didMountNotification)) { _ in app.refreshVolumes() }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.didUnmountNotification)) { _ in app.refreshVolumes() }
    }

    private func updateDock() {
        let root = app.volumes.first(where: { $0.isRoot })
        let junk: Int64? = cleaner.scannedVolumeID == root?.id ? cleaner.totalSize : nil
        DockIcon.update(score: healthScore(volume: root, junk: junk))
    }
}

// MARK: - Menu lateral

struct SidebarView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    let expanded: Bool

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 6) {
            // Logo clicável -> volta sempre para o Início
            Button {
                if app.section != .home { SoundFX.shared.play(.click) }
                app.section = .home
            } label: {
                HStack(spacing: 10) {
                    TurboLogoBadge(theme: theme, size: 40)
                    if expanded {
                        VStack(alignment: .leading, spacing: 0) {
                            (Text("Turbo").foregroundColor(theme.primary) + Text("Clean").foregroundColor(theme.secondary))
                                .font(.system(size: 19, weight: .heavy, design: .rounded))
                            Text("v\(UpdateManager.shared.currentVersion) · Arcade")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundColor(theme.dim)
                        }
                        .fixedSize()
                        .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Voltar para o Início")
            .padding(.top, 8)

            XPBar(theme: theme, compact: !expanded)
                .padding(.vertical, 6)
                .onTapGesture { app.section = .arcade }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(AppSection.groups, id: \.title) { group in
                        if !group.title.isEmpty {
                            if expanded {
                                Text(group.title)
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundColor(theme.dim.opacity(0.85))
                                    .padding(.top, 10)
                                    .padding(.leading, 10)
                                    .fixedSize()
                            } else {
                                Rectangle().fill(theme.dim.opacity(0.25)).frame(width: 24, height: 1)
                                    .padding(.vertical, 6).padding(.leading, 9)
                            }
                        }
                        ForEach(group.sections) { section in
                            sidebarButton(section, theme: theme)
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            // Ações secundárias sutis no rodapé (Histórico discreto + Ajustes)
            if expanded {
                HStack(spacing: 8) {
                    subtleFooterButton(.history, label: "Histórico", theme: theme)
                    subtleFooterButton(.settings, label: "Ajustes", theme: theme)
                }
                .padding(.bottom, 6)
            } else {
                VStack(spacing: 4) {
                    subtleFooterIcon(.history, theme: theme)
                    subtleFooterIcon(.settings, theme: theme)
                }
                .padding(.bottom, 4)
            }

            if let volume = app.selectedVolume {
                if expanded {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(volume.name, systemImage: volume.symbol)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundColor(theme.dim)
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int((volume.freeFraction * 100).rounded()))%")
                                .font(.arcade(10, .bold))
                                .foregroundColor(theme.primary)
                        }
                        NeonProgressBar(theme: theme, value: 1 - volume.freeFraction)
                            .frame(height: 8)
                        Text("\(formatBytes(volume.free)) livres")
                            .font(.arcade(11, .bold))
                            .foregroundColor(theme.text)
                    }
                    .padding(10)
                    .neonPanel(theme, glow: false)
                } else {
                    VStack(spacing: 4) {
                        ZStack(alignment: .bottom) {
                            Capsule().fill(theme.dim.opacity(0.25))
                            Capsule()
                                .fill(LinearGradient(colors: [theme.primary, theme.secondary], startPoint: .bottom, endPoint: .top))
                                .frame(height: 54 * CGFloat(1 - volume.freeFraction))
                                .neonGlow(theme.secondary, radius: 4)
                        }
                        .frame(width: 8, height: 54)
                        Text("\(Int((volume.freeFraction * 100).rounded()))%")
                            .font(.arcade(9, .bold))
                            .foregroundColor(theme.text)
                    }
                    .frame(width: 40)
                    .help("\(volume.name): \(formatBytes(volume.free)) livres")
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.panel.opacity(expanded ? 0.97 : 0.65))
        .clipped()
    }

    private func subtleFooterButton(_ section: AppSection, label: String, theme: Theme) -> some View {
        let selected = app.section == section
        return Button {
            if app.section != section { SoundFX.shared.play(.click) }
            app.section = section
        } label: {
            HStack(spacing: 6) {
                Image(systemName: section.symbol).font(.system(size: 12, weight: .semibold))
                Text(label).font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
            }
            .foregroundColor(selected ? theme.background : theme.dim)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? theme.primary : theme.background.opacity(0.45))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? theme.primary : theme.dim.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func subtleFooterIcon(_ section: AppSection, theme: Theme) -> some View {
        let selected = app.section == section
        return Button {
            if app.section != section { SoundFX.shared.play(.click) }
            app.section = section
        } label: {
            Image(systemName: section.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(selected ? theme.background : theme.dim)
                .frame(width: 38, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? theme.primary : Color.clear))
        }
        .buttonStyle(.plain)
        .help(section.title)
    }

    private func sidebarButton(_ section: AppSection, theme: Theme) -> some View {
        let selected = app.section == section
        return Button {
            if app.section != section { SoundFX.shared.play(.click) }
            app.section = section
        } label: {
            HStack(spacing: 12) {
                Image(systemName: section.symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 24, height: 24)
                if expanded {
                    Text(section.title)
                        .font(.system(size: 13, weight: selected ? .bold : .medium, design: .rounded))
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .foregroundColor(selected ? theme.background : theme.text)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? theme.primary : Color.clear)
            )
            .shadow(color: selected ? theme.primary.opacity(0.6) : .clear, radius: 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(section.title)
    }
}

// MARK: - Seletor de discos conectados (redesenhado na v5.1)

struct VolumePicker: View {
    @EnvironmentObject var app: AppState
    var onChange: (() -> Void)? = nil
    @State private var ejectMessage: String?

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                PanelLED(color: theme.primary, on: true)
                Text("DISPOSITIVOS E HDS CONECTADOS")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(theme.dim)
                HelpButton(theme: theme, text: "Clique em qualquer disco (Mac ou HD externo) para escolher onde fazer a limpeza. Nos HDs externos você também pode ejetar com segurança.", compact: true)
                Spacer()
                Button {
                    SoundFX.shared.play(.click)
                    app.refreshVolumes()
                } label: {
                    Label("Atualizar discos", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .buttonStyle(.borderless)
                .foregroundColor(theme.dim)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(app.volumes) { volume in
                        DiskCartridge(theme: theme, volume: volume, selected: volume.id == app.selectedVolumeID) {
                            guard volume.id != app.selectedVolumeID else { return }
                            SoundFX.shared.play(.whoosh)
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { app.selectedVolumeID = volume.id }
                            onChange?()
                        } onEject: {
                            eject(volume)
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }

            if let ejectMessage {
                HStack(spacing: 8) {
                    Image(systemName: "eject.circle.fill").foregroundColor(theme.secondary)
                    Text(ejectMessage).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundColor(theme.text)
                    Spacer()
                    Button { self.ejectMessage = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless).foregroundColor(theme.dim)
                }
                .padding(10)
                .neonPanel(theme, color: theme.secondary, glow: false)
            }
        }
        .padding(16)
        .vintagePanel(theme, color: theme.primary)
    }

    private func eject(_ volume: VolumeInfo) {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
            SoundFX.shared.play(.undo)
            ejectMessage = "\(volume.name) foi ejetado. Pode desconectar."
        } catch {
            SoundFX.shared.play(.error)
            ejectMessage = "Não deu para ejetar \(volume.name): algum app está usando o disco."
        }
        app.refreshVolumes()
    }
}

/// Card de disco/HD conectado no estilo cartucho Arcade Vintage refinado.
struct DiskCartridge: View {
    let theme: Theme
    let volume: VolumeInfo
    let selected: Bool
    let onSelect: () -> Void
    let onEject: () -> Void
    @State private var hovering = false

    private var usedFraction: Double { 1 - volume.freeFraction }
    private var accentColor: Color {
        if usedFraction > 0.88 { return theme.danger }
        return volume.isRoot ? theme.primary : theme.secondary
    }
    private var kindLabel: String { volume.isRoot ? "MAC PRINCIPAL" : (volume.isInternal ? "INTERNO" : "HD EXTERNO") }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(accentColor.opacity(selected ? 0.24 : 0.12))
                        Image(systemName: volume.symbol)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(selected ? accentColor : theme.dim)
                            .shadow(color: selected ? accentColor.opacity(0.8) : .clear, radius: 6)
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(kindLabel)
                                .font(.system(size: 9, weight: .heavy, design: .rounded))
                                .foregroundColor(selected ? theme.background : theme.text)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(selected ? accentColor : theme.dim.opacity(0.3)))
                            if selected {
                                PanelLED(color: accentColor, on: true)
                            }
                        }
                        Text(volume.name)
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundColor(theme.text)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(formatBytes(volume.free))
                            .font(.arcade(18, .heavy))
                            .foregroundColor(selected ? accentColor : theme.text)
                        Text("livres")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(theme.dim)
                        Spacer()
                        Text("\(Int((usedFraction * 100).rounded()))% usado")
                            .font(.arcade(10, .bold))
                            .foregroundColor(theme.dim)
                    }

                    // Barra de espaço elegante
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.dim.opacity(0.22))
                            Capsule()
                                .fill(LinearGradient(colors: [accentColor, accentColor.opacity(0.65)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, geo.size.width * CGFloat(usedFraction)))
                                .shadow(color: selected ? accentColor.opacity(0.6) : .clear, radius: 4)
                        }
                    }
                    .frame(height: 7)

                    Text("Total: \(formatBytes(volume.total))")
                        .font(.arcade(10, .medium))
                        .foregroundColor(theme.dim)
                }
            }
            .padding(14)
            .frame(width: 245, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [theme.panel, theme.background.opacity(0.95)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? accentColor : theme.dim.opacity(hovering ? 0.6 : 0.25), lineWidth: selected ? 2 : 1)
            )
            .shadow(color: selected ? accentColor.opacity(0.38) : Color.black.opacity(0.3), radius: selected ? 12 : 5, y: 3)
            .offset(y: selected ? -2 : 0)
            .scaleEffect(hovering && !selected ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if !volume.isRoot {
                Button(action: onEject) {
                    Image(systemName: "eject.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(theme.secondary)
                        .background(Circle().fill(theme.background))
                }
                .buttonStyle(.plain)
                .help("Ejetar \(volume.name) com segurança")
                .padding(8)
            }
        }
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hovering = h }
            if h { SoundFX.shared.play(.hover, minInterval: 0.08) }
        }
    }
}

/// Tanque com líquido e onda (anima só quando o disco está ativo ou com o mouse em cima).
struct LiquidTank: View {
    let fraction: Double
    let color: Color
    let background: Color
    let animated: Bool

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                    tank(t: tl.date.timeIntervalSinceReferenceDate)
                }
            } else {
                tank(t: 0)
            }
        }
    }

    private func tank(t: Double) -> some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            let shape = Path(roundedRect: r.insetBy(dx: 1, dy: 1), cornerRadius: 8)
            ctx.fill(shape, with: .color(background))
            ctx.clip(to: shape)
            let level = size.height * (1 - CGFloat(min(1, max(0.02, fraction))))
            for layer in 0..<2 {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height))
                let amp: CGFloat = layer == 0 ? 3 : 2
                let speed = layer == 0 ? 2.4 : -1.7
                for x in stride(from: CGFloat(0), through: size.width, by: 2) {
                    let y = level + sin(Double(x) / 7 + t * speed + Double(layer)) * Double(amp)
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height))
                p.closeSubpath()
                ctx.fill(p, with: .linearGradient(Gradient(colors: [color.opacity(layer == 0 ? 0.95 : 0.5), color.opacity(0.35)]),
                                                  startPoint: CGPoint(x: 0, y: level), endPoint: CGPoint(x: 0, y: size.height)))
            }
            // Bolhas
            for i in 0..<4 {
                let phase = (t * 0.4 + Double(i) * 0.27).truncatingRemainder(dividingBy: 1)
                let y = size.height - CGFloat(phase) * (size.height - level)
                let x = size.width * CGFloat(0.2 + 0.2 * Double(i))
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)), with: .color(.white.opacity(0.35 * (1 - phase))))
            }
            // Marcas
            for i in 1..<4 {
                let y = size.height * CGFloat(i) / 4
                ctx.fill(Path(CGRect(x: size.width - 7, y: y, width: 5, height: 1)), with: .color(.white.opacity(0.3)))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.8), lineWidth: 1.5))
        .shadow(color: color.opacity(0.6), radius: 6)
    }
}

/// Encaixe vazio: convida a conectar um HD/SSD.
struct EmptyDiskSlot: View {
    let theme: Theme
    let onRefresh: () -> Void

    var body: some View {
        Button(action: onRefresh) {
            VStack(spacing: 6) {
                Image(systemName: "cable.connector")
                    .font(.system(size: 20, weight: .bold))
                Text("ENCAIXE LIVRE")
                    .font(.mono(9, .black))
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 10))
            }
            .foregroundColor(theme.dim)
            .frame(width: 96, height: 102)
            .background(
                RoundedRectangle(cornerRadius: 14).stroke(theme.dim.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
        }
        .buttonStyle(.plain)
        .help("Conecte um HD ou SSD. Clique para atualizar a lista.")
    }
}

// MARK: - Boot de abertura

struct BootView: View {
    @EnvironmentObject var app: AppState
    let onFinish: () -> Void
    @State private var visibleLines = 0
    @State private var cursorOn = true
    @State private var showCartridge = true

    private let lines = [
        "TURBOCLEAN OS v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")  (C) 2026",
        "PROCESSADOR APPLE M1 ............ OK",
        "MEMÓRIA ......................... OK",
        "VERIFICANDO DISCOS .............. OK",
        "CARREGANDO TURBINA .............. OK",
        "VOZES NEURAIS ................... OK",
        "INTELIGÊNCIA ARTIFICIAL ......... OK",
        "MODO SEGURO ..................... ATIVO",
        "",
        "SISTEMA PRONTO.",
    ]

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.background.opacity(0.97).ignoresSafeArea()
            if showCartridge {
                CartridgeIntro(theme: theme)
                    .transition(.scale(scale: 1.6).combined(with: .opacity))
            } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<min(visibleLines, lines.count), id: \.self) { i in
                    Text(lines[i])
                        .font(.mono(15, i == 0 || i == lines.count - 1 ? .bold : .regular))
                        .foregroundColor(i == lines.count - 1 ? theme.secondary : theme.primary)
                        .neonGlow(theme.primary, radius: 3)
                }
                Rectangle()
                    .fill(theme.primary)
                    .frame(width: 10, height: 18)
                    .opacity(cursorOn ? 1 : 0)
                Spacer().frame(height: 30)
                Text("clique para pular")
                    .font(.mono(10))
                    .foregroundColor(theme.dim)
            }
            .frame(width: 480, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onFinish() }
        .task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            withAnimation(.easeIn(duration: 0.3)) { showCartridge = false }
            for i in 1...lines.count {
                try? await Task.sleep(nanoseconds: 170_000_000)
                visibleLines = i
                cursorOn.toggle()
                if i == lines.count {
                    SoundFX.shared.play(.boot)
                } else if !lines[i - 1].isEmpty {
                    SoundFX.shared.play(.bootLine)
                }
            }
            try? await Task.sleep(nanoseconds: 900_000_000)
            onFinish()
        }
    }
}

// MARK: - Comemoração

struct CelebrationView: View {
    @EnvironmentObject var app: AppState
    let report: CleanReport
    let onClose: () -> Void
    @State private var appear = false

    var body: some View {
        let theme = app.theme
        let total = report.freed + report.movedToTrash
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
                .onTapGesture { onClose() }
            ConfettiView(colors: [theme.primary, theme.secondary, theme.accent, theme.danger, .white])
                .ignoresSafeArea()
            VStack(spacing: 18) {
                GlitchText(text: "STAGE CLEAR!", font: .mono(40, .black), color: theme.secondary, theme: theme, intensity: 0.8)
                    .scaleEffect(appear ? 1 : 2.5)
                    .opacity(appear ? 1 : 0)
                Text("MISSÃO CUMPRIDA · +\(AchievementStore.xp(for: HistoryEntry(date: Date(), kind: .clean, title: "", detail: "", bytes: report.freed + report.movedToTrash))) XP")
                    .font(.mono(13, .bold))
                    .foregroundColor(theme.primary)
                    .neonGlow(theme.primary)
                Text("Você liberou")
                    .font(.mono(14))
                    .foregroundColor(theme.text)
                Text(formatBytes(total))
                    .font(.mono(64, .black))
                    .foregroundColor(theme.primary)
                    .neonGlow(theme.primary, radius: 14)
                    .scaleEffect(appear ? 1 : 0.4)
                HStack(spacing: 14) {
                    Text("SAÚDE")
                        .font(.mono(12, .bold))
                        .foregroundColor(theme.dim)
                    Text("\(Int(report.scoreBefore))")
                        .font(.mono(26, .black))
                        .foregroundColor(theme.danger)
                    Image(systemName: "arrow.right")
                        .foregroundColor(theme.text)
                    Text("\(Int(appear ? report.scoreAfter : report.scoreBefore))")
                        .font(.mono(26, .black))
                        .foregroundColor(theme.primary)
                        .neonGlow(theme.primary)
                        .animation(.easeOut(duration: 1.2), value: appear)
                }
                if report.movedToTrash > 0 {
                    Text("\(formatBytes(report.movedToTrash)) estão na Lixeira (modo seguro).\nEsvazie a Lixeira quando tiver certeza, para liberar de vez.")
                        .font(.mono(11))
                        .foregroundColor(theme.dim)
                        .multilineTextAlignment(.center)
                }
                if report.failures > 0 {
                    Text("\(report.failures) itens estavam em uso e foram mantidos. Isso é normal.")
                        .font(.mono(11))
                        .foregroundColor(theme.dim)
                }
                Button("Show!") { onClose() }
                    .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true, big: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(40)
            .neonPanel(theme, color: theme.secondary)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { appear = true }
        }
    }
}


// MARK: - Tela de limpeza em andamento

struct CleaningOverlay: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.background.opacity(0.92).ignoresSafeArea()
            SynthwaveBackground(theme: theme).opacity(0.35).ignoresSafeArea()
            VStack(spacing: 22) {
                VacuumRobotView(theme: theme)
                    .frame(width: 420, height: 170)
                GlitchText(text: "TURBO LIMPEZA EM ANDAMENTO", font: .mono(22, .black), color: theme.text, theme: theme, intensity: 1.2)
                Text(formatBytes(cleaner.freedSoFar))
                    .font(.mono(54, .black))
                    .foregroundColor(theme.primary)
                    .neonGlow(theme.primary, radius: 12)
                    .animation(.easeOut(duration: 0.2), value: cleaner.freedSoFar)
                NeonProgressBar(theme: theme, value: cleaner.cleanProgress)
                    .frame(maxWidth: 480)
                Text(cleaner.currentItemName)
                    .font(.mono(12))
                    .foregroundColor(theme.dim)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 480)
                HackerLog(lines: Array(cleaner.logLines.suffix(8)), theme: theme)
                    .frame(maxWidth: 560)
                    .frame(height: 150)
            }
        }
    }
}

// MARK: - Tour de boas-vindas

struct TourView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let text: String
    }

    private let pages: [Page] = [
        Page(symbol: "bolt.fill", title: "BEM-VINDO AO TURBOCLEAN",
             text: "Ele acha o lixo que deixa o Mac pesado, organiza suas pastas e mostra tudo antes de mexer em qualquer coisa."),
        Page(symbol: "list.number", title: "LIMPAR É 1, 2, 3",
             text: "1. ANALISAR: ele varre o disco.\n2. REVISAR: o lixo seguro já vem marcado; o resto você decide.\n3. LIMPAR: um clique, e ele mostra quanto liberou."),
        Page(symbol: "lock.shield.fill", title: "SEGURANÇA EM PRIMEIRO LUGAR",
             text: "Documentos, fotos, senhas e arquivos do sistema nunca são tocados. Coisas pessoais vão para a Lixeira. Organizações podem ser desfeitas no Histórico."),
        Page(symbol: "lock.open.fill", title: "LIBERE A LIMPEZA COMPLETA",
             text: "Para limpar a Lixeira e o WhatsApp, o macOS pede “Acesso Total ao Disco”. Clique no botão abaixo, ligue o TurboClean na lista e reabra o app."),
    ]

    var body: some View {
        let theme = app.theme
        let p = pages[page]
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: p.symbol)
                    .font(.system(size: 46, weight: .bold))
                    .foregroundColor(theme.primary)
                    .neonGlow(theme.primary, radius: 10)
                GlitchText(text: p.title, font: .mono(20, .black), color: theme.text, theme: theme, intensity: 0.6)
                Text(p.text)
                    .font(.mono(13))
                    .foregroundColor(theme.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 460)
                if page == pages.count - 1 && !cleaner.fullDiskAccess {
                    Button("Abrir Acesso Total ao Disco") { cleaner.openFullDiskAccessSettings() }
                        .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true))
                }
                HStack(spacing: 8) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        Circle()
                            .fill(i == page ? theme.primary : theme.dim.opacity(0.4))
                            .frame(width: 8, height: 8)
                    }
                }
                HStack {
                    Button("Pular") { finish() }
                        .buttonStyle(NeonButtonStyle(color: theme.dim))
                    Spacer()
                    Button(page == pages.count - 1 ? "Começar" : "Próximo") {
                        if page == pages.count - 1 {
                            finish()
                        } else {
                            SoundFX.shared.play(.whoosh)
                            withAnimation { page += 1 }
                        }
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                    .keyboardShortcut(.defaultAction)
                }
                .frame(width: 460)
            }
            .padding(36)
            .neonPanel(theme, color: theme.primary)
        }
    }

    private func finish() {
        SoundFX.shared.play(.found)
        withAnimation { app.showTour = false }
        UserDefaults.standard.set(true, forKey: "tourDone")
    }
}
