import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore

    private var junk: Int64? {
        cleaner.scannedVolumeID == app.selectedVolume?.id && !cleaner.isScanning ? cleaner.totalSize : nil
    }

    @ObservedObject private var game = GameStore.shared

    var body: some View {
        let theme = app.theme
        let volume = app.selectedVolume
        let score = healthScore(volume: volume, junk: junk)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    ScreenHeader(theme: theme, title: "Central de Comando", subtitle: "Tudo do seu Mac num painel só", symbol: "gauge.with.dots.needle.67percent")
                    HelpButton(theme: theme, text: "Velocímetro: nota de 0 a 100 do Mac (espaço livre + lixo).\nHolograma: o disco (passe o mouse para girar). Roxo = arquivos e apps, rosa = lixo.\nTURBO: analisa e você revisa antes de limpar.\nTURBO DE UM BOTÃO: limpeza segura + fecha apps pesados que você marcar.\nCOCKPIT: monitor em tela cheia.\nOs ícones grandes abrem cada ferramenta, separadas por assunto.\nClique no robô para ele falar.")
                }
                VolumePicker()

                // Painel principal: velocímetro, robô 3D e holograma (se reorganiza conforme o tamanho da janela)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16)], spacing: 16) {
                    SpeedometerGauge(theme: theme, value: score, label: healthLabel(score))
                        .frame(width: 250, height: 210)
                        .frame(maxWidth: .infinity)
                        .padding(12)
                        .neonPanel(theme)
                        .help(junk == nil ? "Saúde do Mac. Faça uma análise para a nota ficar exata." : "Saúde do Mac: espaço livre + lixo encontrado.")
                    VStack(spacing: 4) {
                        Robot3DView(theme: theme, mood: robotMood)
                            .frame(height: 190)
                        Text(mascotMessage).font(.mono(10, .bold)).foregroundColor(theme.text).multilineTextAlignment(.center).lineLimit(2)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .neonPanel(theme, color: theme.accent)
                    .help("Clique no robô!")
                    if let volume = volume {
                        let junkBytes = junk ?? 0
                        let junkFraction = volume.total > 0 ? Double(junkBytes) / Double(volume.total) : 0
                        VStack(spacing: 6) {
                            InteractiveHologram(theme: theme, usedFraction: 1 - volume.freeFraction, junkFraction: junkFraction, size: 180)
                            HStack(spacing: 16) {
                                chip(theme.primary, "circle.fill", formatBytes(volume.free), "Livre")
                                chip(theme.secondary, "trash.circle.fill", junk == nil ? "?" : formatBytes(junkBytes), "Lixo")
                                chip(theme.accent, "internaldrive.fill", formatBytes(max(0, volume.used - junkBytes)), "Arquivos e apps")
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .neonPanel(theme, color: theme.secondary)
                    }
                }

                // Botões grandes de ação
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    bigAction(theme, "TURBO", "Analisar e limpar", "bolt.fill", theme.secondary) {
                        SoundFX.shared.play(.turbo)
                        app.section = .clean
                        cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                    }
                    .disabled(cleaner.isBusy)
                    bigAction(theme, "TURBO 1 BOTÃO", "Limpa e alivia a memória", "speedometer", theme.primary) {
                        withAnimation { app.showTurbo = true }
                    }
                    bigAction(theme, Unlocks.cockpit ? "COCKPIT" : "COCKPIT 🔒", Unlocks.cockpit ? "Monitor em tela cheia" : "Libera no nível \(Unlocks.cockpitLevel)", "airplane", theme.accent) {
                        if Unlocks.cockpit { withAnimation { app.showCockpit = true } } else { SoundFX.shared.play(.error) }
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                    BossView(theme: theme, junk: junk)
                        .padding(14)
                        .neonPanel(theme, color: theme.danger, glow: false)
                    VStack(spacing: 12) {
                        ForecastCard(theme: theme)
                        trashRow(theme)
                    }
                    MissionsPanel(theme: theme, compact: true)
                }

                if !cleaner.fullDiskAccess {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.open.trianglebadge.exclamationmark")
                            .font(.system(size: 20))
                            .foregroundColor(theme.danger)
                        Text("Dica: libere o “Acesso Total ao Disco” para o TurboClean limpar também a Lixeira e o WhatsApp.")
                            .font(.mono(11))
                            .foregroundColor(theme.text)
                        Spacer()
                        Button("Abrir Ajustes") { cleaner.openFullDiskAccessSettings() }
                            .buttonStyle(NeonButtonStyle(color: theme.danger))
                    }
                    .padding(12)
                    .neonPanel(theme, color: theme.danger, glow: false)
                }

                // Ferramentas por assunto, com ícones grandes
                ForEach(AppSection.groups.filter { !$0.title.isEmpty }, id: \.title) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(group.title).font(.mono(11, .black)).foregroundColor(theme.dim)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                            ForEach(group.sections) { section in
                                ToolTile(theme: theme, section: section) {
                                    SoundFX.shared.play(.click)
                                    app.section = section
                                }
                            }
                        }
                    }
                }

                // Placar de fliperama
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    arcadeStat(theme, "arrow.down.circle.fill", "Liberado no total") { ArcadeNumber(bytes: history.totalFreed, color: theme.primary, height: 24) }
                    arcadeStat(theme, "folder.fill", "Arquivos organizados") { SevenSegmentText(text: "\(min(history.filesOrganized, 99999))", color: theme.secondary, height: 24) }
                    arcadeStat(theme, "flame.fill", "Dias seguidos (ofensiva)") { SevenSegmentText(text: "\(game.streak)", color: Color.orange, height: 24) }
                }
            }
            .padding(26)
            .frame(maxWidth: 1500)
            .frame(maxWidth: .infinity)
        }
        .onAppear { cleaner.refreshTrashSize() }
    }

    private var robotMood: Robot3DMood {
        switch mood {
        case .happy: return .happy
        case .sad: return .sad
        case .eating: return .eating
        case .worried: return .worried
        case .idle: return .idle
        }
    }

    private func trashRow(_ theme: Theme) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "trash.fill")
                .font(.system(size: 22))
                .foregroundColor(theme.danger)
                .neonGlow(theme.danger, radius: 5)
            VStack(alignment: .leading, spacing: 3) {
                ArcadeNumber(bytes: cleaner.trashSize, color: theme.danger, height: 18)
                if let msg = cleaner.trashMessage {
                    Text(msg).font(.mono(9)).foregroundColor(theme.primary).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            EmptyTrashButton()
        }
        .padding(12)
        .neonPanel(theme, color: theme.danger, glow: false)
    }

    private func bigAction(_ theme: Theme, _ title: String, _ subtitle: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 30, weight: .black))
                    .foregroundColor(color)
                    .neonGlow(color, radius: 8)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.mono(17, .black)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.7)
                    Text(subtitle).font(.mono(10)).foregroundColor(theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .neonPanel(theme, color: color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var mood: MascotMood {
        if cleaner.isScanning { return .eating }
        guard let j = junk else { return .idle }
        if j > 3_000_000_000 { return .sad }
        if j > 800_000_000 { return .worried }
        return .happy
    }

    private var mascotMessage: String {
        if cleaner.isScanning { return "Nhac nhac... procurando lixo!" }
        guard let j = junk else { return "Aperte TURBO e eu acho o lixo pra você!" }
        if j > 3_000_000_000 { return "Socorro! \(formatBytes(j)) de lixo. Vamos derrotar esse chefão?" }
        if j > 800_000_000 { return "Tem \(formatBytes(j)) de lixo. Bora limpar?" }
        return "Mac turbinado! Tá tudo limpinho."
    }

    private func chip(_ color: Color, _ symbol: String, _ value: String, _ help: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundColor(color).neonGlow(color, radius: 4)
            Text(value).font(.mono(12, .black)).foregroundColor(app.theme.text).lineLimit(1)
        }
        .help(help)
    }

    private func arcadeStat<V: View>(_ theme: Theme, _ symbol: String, _ help: String, @ViewBuilder value: () -> V) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 22, weight: .bold)).foregroundColor(theme.primary).neonGlow(theme.primary, radius: 4)
            value()
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme, glow: false)
        .help(help)
    }

    private func howTo(_ theme: Theme, _ n: String, _ title: String, _ text: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n)
                .font(.mono(16, .black))
                .foregroundColor(theme.background)
                .frame(width: 30, height: 30)
                .background(Circle().fill(theme.primary))
                .neonGlow(theme.primary, radius: 5)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                    Text(title).font(.mono(12, .black))
                }
                .foregroundColor(theme.primary)
                Text(text)
                    .font(.mono(10))
                    .foregroundColor(theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme, glow: false)
    }

    private func legend(_ color: Color, _ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 9, height: 9).neonGlow(color, radius: 3)
            Text(label).font(.mono(11)).foregroundColor(app.theme.text)
            Spacer()
            Text(value).font(.mono(11, .bold)).foregroundColor(app.theme.text)
        }
        .frame(width: 240)
    }

    private func stat(_ theme: Theme, _ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol)
                .foregroundColor(theme.primary)
            Text(value)
                .font(.mono(17, .black))
                .foregroundColor(theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.mono(9, .bold))
                .foregroundColor(theme.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme, glow: false)
    }
}

/// Ícone grande de ferramenta na Central de Comando.
struct ToolTile: View {
    let theme: Theme
    let section: AppSection
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: section.symbol)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(hover ? theme.secondary : theme.primary)
                    .neonGlow(hover ? theme.secondary : theme.primary, radius: hover ? 10 : 5)
                    .frame(height: 38)
                Text(section.title)
                    .font(.mono(10, .bold))
                    .foregroundColor(theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.vertical, 16)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 104)
            .neonPanel(theme, color: hover ? theme.secondary : nil, glow: hover)
            .scaleEffect(hover ? 1.04 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover = h }
            if h { SoundFX.shared.play(.hover) }
        }
        .help(section.title)
    }
}
