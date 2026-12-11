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

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.background.ignoresSafeArea()
            HStack(spacing: 0) {
                SidebarView()
                Rectangle()
                    .fill(theme.primary.opacity(0.35))
                    .frame(width: 1)
                    .neonGlow(theme.primary, radius: 4)
                Group {
                    switch app.section {
                    case .home: HomeView()
                    case .clean: CleanView()
                    case .organizer: OrganizerView()
                    case .large: LargeFilesView()
                    case .history: HistoryView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ScanlinesOverlay().ignoresSafeArea()
            if cleaner.showCelebration, let report = cleaner.lastReport {
                CelebrationView(report: report) { cleaner.showCelebration = false }
                    .transition(.opacity)
            }
            if app.showBoot {
                BootView { withAnimation(.easeOut(duration: 0.3)) { app.showBoot = false } }
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 980, minHeight: 680)
        .preferredColorScheme(.dark)
        .tint(theme.primary)
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.didMountNotification)) { _ in app.refreshVolumes() }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.didUnmountNotification)) { _ in app.refreshVolumes() }
    }
}

// MARK: - Menu lateral

struct SidebarView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TurbineView(theme: theme, speed: cleaner.isBusy ? 0.9 : 0.08, size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("TURBO")
                        .font(.mono(18, .black))
                        .foregroundColor(theme.primary)
                    + Text("CLEAN")
                        .font(.mono(18, .black))
                        .foregroundColor(theme.secondary)
                    Text("v1.0 // MAC MINI M1")
                        .font(.mono(9))
                        .foregroundColor(theme.dim)
                }
            }
            .neonGlow(theme.primary, radius: 3)
            .padding(.bottom, 22)
            .padding(.top, 8)

            ForEach(AppSection.allCases) { section in
                let selected = app.section == section
                Button {
                    app.section = section
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 22)
                        Text(section.title)
                            .font(.mono(13, selected ? .bold : .regular))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .foregroundColor(selected ? theme.background : theme.text)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? theme.primary : Color.clear)
                    )
                    .shadow(color: selected ? theme.primary.opacity(0.8) : .clear, radius: 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if let volume = app.selectedVolume {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DISCO: \(volume.name.uppercased())")
                        .font(.mono(10, .bold))
                        .foregroundColor(theme.dim)
                        .lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.dim.opacity(0.25))
                            Capsule()
                                .fill(LinearGradient(colors: [theme.primary, theme.secondary], startPoint: .leading, endPoint: .trailing))
                                .frame(width: geo.size.width * CGFloat(1 - volume.freeFraction))
                                .neonGlow(theme.secondary, radius: 4)
                        }
                    }
                    .frame(height: 8)
                    Text("\(formatBytes(volume.free)) livres")
                        .font(.mono(11, .bold))
                        .foregroundColor(theme.text)
                }
                .padding(12)
                .neonPanel(theme, glow: false)
            }
        }
        .padding(16)
        .frame(width: 236)
        .background(theme.panel.opacity(0.55))
    }
}

// MARK: - Seletor de disco

struct VolumePicker: View {
    @EnvironmentObject var app: AppState
    var onChange: (() -> Void)? = nil

    var body: some View {
        let theme = app.theme
        HStack(spacing: 8) {
            ForEach(app.volumes) { volume in
                let selected = volume.id == app.selectedVolumeID
                Button {
                    guard !selected else { return }
                    app.selectedVolumeID = volume.id
                    onChange?()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: volume.symbol)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(volume.name)
                                .font(.mono(12, .bold))
                                .lineLimit(1)
                            Text("\(formatBytes(volume.free)) livres de \(formatBytes(volume.total))")
                                .font(.mono(9))
                                .foregroundColor(selected ? theme.background.opacity(0.8) : theme.dim)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .foregroundColor(selected ? theme.background : theme.text)
                    .background(RoundedRectangle(cornerRadius: 8).fill(selected ? theme.primary : theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.primary.opacity(selected ? 1 : 0.4), lineWidth: 1))
                    .shadow(color: selected ? theme.primary.opacity(0.7) : .clear, radius: 6)
                }
                .buttonStyle(.plain)
            }
            Button {
                app.refreshVolumes()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .foregroundColor(theme.dim)
            .help("Atualizar a lista de discos")
        }
    }
}

// MARK: - Boot de abertura

struct BootView: View {
    @EnvironmentObject var app: AppState
    let onFinish: () -> Void
    @State private var visibleLines = 0
    @State private var cursorOn = true

    private let lines = [
        "TURBOCLEAN OS v1.0  (C) 2026",
        "PROCESSADOR APPLE M1 ............ OK",
        "MEMÓRIA ......................... OK",
        "VERIFICANDO DISCOS .............. OK",
        "CARREGANDO TURBINA .............. OK",
        "MODO SEGURO ..................... ATIVO",
        "",
        "SISTEMA PRONTO.",
    ]

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.background.opacity(0.97).ignoresSafeArea()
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
        .contentShape(Rectangle())
        .onTapGesture { onFinish() }
        .task {
            for i in 1...lines.count {
                try? await Task.sleep(nanoseconds: 170_000_000)
                visibleLines = i
                cursorOn.toggle()
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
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
                Text("MISSÃO CUMPRIDA!")
                    .font(.mono(16, .bold))
                    .foregroundColor(theme.secondary)
                    .neonGlow(theme.secondary)
                Text("Você liberou")
                    .font(.mono(14))
                    .foregroundColor(theme.text)
                Text(formatBytes(total))
                    .font(.mono(64, .black))
                    .foregroundColor(theme.primary)
                    .neonGlow(theme.primary, radius: 14)
                    .scaleEffect(appear ? 1 : 0.4)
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
            NSSound(named: "Glass")?.play()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { appear = true }
        }
    }
}
