import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore

    private var junk: Int64? {
        cleaner.scannedVolumeID == app.selectedVolume?.id && !cleaner.isScanning ? cleaner.totalSize : nil
    }

    var body: some View {
        let theme = app.theme
        let volume = app.selectedVolume
        let score = healthScore(volume: volume, junk: junk)
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        ScreenHeader(theme: theme, title: "Painel", subtitle: "Saúde do seu Mac em tempo real", symbol: "gauge.with.dots.needle.67percent")
                        HelpButton(theme: theme, text: "Velocímetro: nota de 0 a 100 do Mac (espaço livre + lixo).\nHolograma: o disco. Roxo = arquivos e apps, rosa = lixo, o resto está livre.\nChefão do Lixo: a vida dele é o lixo encontrado. Limpe para derrotá-lo!\nTURBO: 1) analisa, 2) você revisa, 3) limpa.\nClique no robô para ganhar dicas.")
                    }
                    VolumePicker()

                    HStack(alignment: .top, spacing: 20) {
                        // Velocímetro
                        VStack(spacing: 4) {
                            SpeedometerGauge(theme: theme, value: score, label: healthLabel(score))
                                .frame(width: 260, height: 220)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .neonPanel(theme)
                        .help(junk == nil ? "Saúde do Mac. Faça uma análise para a nota ficar exata." : "Saúde do Mac: espaço livre + lixo encontrado.")

                        // Holograma do disco
                        VStack(spacing: 6) {
                            if let volume = volume {
                                let junkBytes = junk ?? 0
                                let usedFraction = 1 - volume.freeFraction
                                let junkFraction = volume.total > 0 ? Double(junkBytes) / Double(volume.total) : 0
                                HologramDisk(theme: theme, usedFraction: usedFraction, junkFraction: junkFraction, size: 190)
                                HStack(spacing: 16) {
                                    chip(theme.primary, "circle.fill", formatBytes(volume.free), "Livre")
                                    chip(theme.secondary, "trash.circle.fill", junk == nil ? "?" : formatBytes(junkBytes), "Lixo")
                                    chip(theme.accent, "internaldrive.fill", formatBytes(max(0, volume.used - junkBytes)), "Arquivos e apps")
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                        .neonPanel(theme, color: theme.secondary)
                    }

                    // Chefão + TURBO + robô
                    HStack(spacing: 18) {
                        BossView(theme: theme, junk: junk)
                            .frame(maxWidth: .infinity)
                        Button {
                            SoundFX.shared.play(.turbo)
                            app.section = .clean
                            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "bolt.fill")
                                Text("TURBO")
                            }
                            .frame(minWidth: 180)
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                        .disabled(cleaner.isBusy)
                        .help("Analisa o disco escolhido. Você revisa antes de apagar.")
                    }
                    .padding(18)
                    .neonPanel(theme, color: theme.danger)

                    MascotView(theme: theme, mood: mood, message: mascotMessage)
                        .padding(.horizontal, 6)

                    // Lixeira
                    HStack(spacing: 16) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 26))
                            .foregroundColor(theme.danger)
                            .neonGlow(theme.danger, radius: 5)
                        VStack(alignment: .leading, spacing: 3) {
                            ArcadeNumber(bytes: cleaner.trashSize, color: theme.danger, height: 22)
                            if let msg = cleaner.trashMessage {
                                Text(msg).font(.mono(10)).foregroundColor(theme.primary)
                            }
                        }
                        Spacer()
                        EmptyTrashButton()
                    }
                    .padding(16)
                    .neonPanel(theme, color: theme.danger, glow: false)
                    .onAppear { cleaner.refreshTrashSize() }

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

                    // Placar de fliperama
                    HStack(spacing: 14) {
                        arcadeStat(theme, "arrow.down.circle.fill", "Liberado no total") { ArcadeNumber(bytes: history.totalFreed, color: theme.primary, height: 24) }
                        arcadeStat(theme, "folder.fill", "Arquivos organizados") { SevenSegmentText(text: "\(min(history.filesOrganized, 99999))", color: theme.secondary, height: 24) }
                        arcadeStat(theme, "sparkles", "Limpezas feitas") { SevenSegmentText(text: "\(history.entries.filter { $0.kind == .clean }.count)", color: theme.accent, height: 24) }
                    }
                }
                .padding(26)
            }
        }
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
