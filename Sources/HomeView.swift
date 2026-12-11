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
            SynthwaveBackground(theme: theme)
                .opacity(0.55)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ScreenHeader(theme: theme, title: "Painel", subtitle: "Saúde do seu Mac em tempo real", symbol: "gauge.with.dots.needle.67percent")
                    VolumePicker()

                    HStack(alignment: .top, spacing: 20) {
                        // Velocímetro
                        VStack(spacing: 8) {
                            Text("SAÚDE DO MAC")
                                .font(.mono(12, .bold))
                                .foregroundColor(theme.dim)
                            SpeedometerGauge(theme: theme, value: score, label: healthLabel(score))
                                .frame(width: 260, height: 220)
                            Text(junk == nil ? "Faça uma análise para a nota ficar exata" : "Nota baseada no espaço livre e no lixo encontrado")
                                .font(.mono(10))
                                .foregroundColor(theme.dim)
                                .multilineTextAlignment(.center)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity)
                        .neonPanel(theme)

                        // Anel do disco
                        VStack(spacing: 12) {
                            Text("OCUPAÇÃO DO DISCO")
                                .font(.mono(12, .bold))
                                .foregroundColor(theme.dim)
                            if let volume = volume {
                                let junkBytes = junk ?? 0
                                let usedOther = max(0, volume.used - junkBytes)
                                ZStack {
                                    RingChart(segments: [
                                        RingSegment(label: "Usado", value: Double(usedOther), color: theme.accent),
                                        RingSegment(label: "Lixo", value: Double(junkBytes), color: theme.secondary),
                                        RingSegment(label: "Livre", value: Double(volume.free), color: theme.primary),
                                    ])
                                    VStack(spacing: 2) {
                                        Text("\(Int((volume.freeFraction * 100).rounded()))%")
                                            .font(.mono(30, .black))
                                            .foregroundColor(theme.text)
                                        Text("LIVRE")
                                            .font(.mono(10, .bold))
                                            .foregroundColor(theme.dim)
                                    }
                                }
                                .frame(width: 180, height: 180)
                                VStack(alignment: .leading, spacing: 5) {
                                    legend(theme.accent, "Arquivos e apps", formatBytes(usedOther))
                                    legend(theme.secondary, "Lixo encontrado", junk == nil ? "analise" : formatBytes(junkBytes))
                                    legend(theme.primary, "Livre", formatBytes(volume.free))
                                }
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity)
                        .neonPanel(theme, color: theme.secondary)
                    }

                    // Botão TURBO
                    HStack(spacing: 20) {
                        Button {
                            SoundFX.shared.play(.turbo)
                            app.section = .clean
                            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "bolt.fill")
                                Text("TURBO")
                            }
                            .frame(minWidth: 220)
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                        .disabled(cleaner.isBusy)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Análise e limpeza rápida")
                                .font(.mono(14, .bold))
                                .foregroundColor(theme.text)
                            Text("Procura caches, temporários, logs e Lixeira no disco escolhido. Você revisa antes de apagar.")
                                .font(.mono(11))
                                .foregroundColor(theme.dim)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .neonPanel(theme, color: theme.secondary)

                    // Lixeira
                    HStack(spacing: 16) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 26))
                            .foregroundColor(theme.danger)
                            .neonGlow(theme.danger, radius: 5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Lixeira")
                                .font(.mono(14, .bold))
                                .foregroundColor(theme.text)
                            Text(cleaner.trashSize.map { "\(formatBytes($0)) ocupando espaço" } ?? "Esvazie com um clique para liberar espaço de verdade")
                                .font(.mono(11))
                                .foregroundColor(theme.dim)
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

                    // Como funciona
                    HStack(spacing: 12) {
                        howTo(theme, "1", "ANALISAR", "Clique em TURBO. Ele varre o disco atrás de lixo.", "magnifyingglass")
                        howTo(theme, "2", "REVISAR", "O lixo seguro já vem marcado. O resto, você decide.", "checklist")
                        howTo(theme, "3", "LIMPAR", "Um clique e pronto. Ele mostra quanto liberou.", "bolt.fill")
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

                    // Placar
                    HStack(spacing: 14) {
                        stat(theme, "LIBERADO NO TOTAL", formatBytes(history.totalFreed), "arrow.down.circle")
                        stat(theme, "ARQUIVOS ORGANIZADOS", "\(history.filesOrganized)", "folder")
                        stat(theme, "LIMPEZAS FEITAS", "\(history.entries.filter { $0.kind == .clean }.count)", "sparkles")
                        stat(theme, "ÚLTIMA ANÁLISE", cleaner.lastScanDate.map { formatDate($0) } ?? "—", "clock")
                    }
                }
                .padding(26)
            }
        }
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
