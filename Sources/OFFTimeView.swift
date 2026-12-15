import SwiftUI

struct OFFTimeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var offtime: OFFTimeStore
    @State private var selectDiskMode = false

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 18) {
            header(theme)

            if let banner = offtime.alertBanner {
                alertStrip(theme, text: banner)
            }

            if offtime.page == .grid {
                gridView(theme)
            } else {
                subpageView(theme)
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Cabeçalho

    private func header(_ theme: Theme) -> some View {
        HStack(spacing: 14) {
            if offtime.page != .grid {
                Button {
                    SoundFX.shared.play(.click)
                    offtime.page = .grid
                } label: {
                    Label("Voltar", systemImage: "chevron.left")
                        .font(.mono(12, .bold))
                }
                .buttonStyle(NeonButtonStyle(color: theme.dim))
            }

            ScreenHeader(
                theme: theme,
                title: pageTitle,
                subtitle: "",
                symbol: pageSymbol,
                helpText: pageHelp
            )

            Spacer()

            liveStatusPill(theme)
        }
    }

    private var pageTitle: String {
        switch offtime.page {
        case .grid: return "OFFTime"
        case .timer: return "Temporizador"
        case .safeShutdown: return "Safe Shutdown"
        case .smartFinish: return "Smart Finish"
        case .blackScreen: return "Blackout"
        case .smartAlert: return "Smart Alert"
        }
    }

    private var pageSymbol: String {
        switch offtime.page {
        case .grid: return "power.circle.fill"
        case .timer: return "timer"
        case .safeShutdown: return "externaldrive.badge.checkmark"
        case .smartFinish: return "play.rectangle.on.rectangle"
        case .blackScreen: return "moon.fill"
        case .smartAlert: return "bell.badge.fill"
        }
    }

    private var pageHelp: String {
        switch offtime.page {
        case .grid:
            return "Central de energia do TurboClean. Programe desligamentos com ejeção segura de HDs, monitore apps ou ative o blackout total da tela."
        case .timer:
            return "Defina horas, minutos e segundos. Ao terminar, o Mac pode apenas avisar, ativar Blackout, desligar ou reiniciar com ejeção segura de discos."
        case .safeShutdown:
            return "Etapa 1 ejeta seus HDs/SSDs externos sem forçar. Etapa 2 só libera Desligar ou Reiniciar depois que todos os discos forem confirmados."
        case .smartFinish:
            return "Acompanha um aplicativo ou PID em execução. Quando ele encerrar, avisa ou inicia a contagem de segurança para desligar/reiniciar."
        case .blackScreen:
            return "Cobre todos os monitores com preto absoluto (#000000) e oculta o mouse sem desligar os hubs USB. Mexa o mouse, clique ou aperte qualquer tecla para voltar."
        case .smartAlert:
            return "Avisa antes de desligar ou reiniciar o Mac, permitindo adiar +5 minutos ou cancelar tudo rapidamente."
        }
    }

    private func liveStatusPill(_ theme: Theme) -> some View {
        let active = offtime.running || offtime.paused || offtime.smartWaiting || offtime.ejecting || offtime.blackoutActive
        let color = active ? theme.secondary : theme.dim
        return HStack(spacing: 10) {
            PanelLED(color: color, on: active)
            Text(offtime.running || offtime.paused ? "\(offtime.stateLabel) · \(offtime.clockText)" : offtime.stateLabel)
                .font(.mono(12, .bold))
                .foregroundColor(active ? theme.text : theme.dim)

            if offtime.running && offtime.selectedAction.isPowerOff && !offtime.ejecting {
                Button("+5m") { offtime.delayFiveMinutes() }
                    .buttonStyle(NeonButtonStyle(color: theme.accent))
            }
            if offtime.isBusy || offtime.blackoutActive {
                Button("Cancelar") { offtime.cancelAll() }
                    .buttonStyle(NeonButtonStyle(color: theme.danger))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .vintagePanel(theme, color: color, lit: active)
    }

    private func alertStrip(_ theme: Theme, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(theme.accent)
            Text(text)
                .font(.mono(12, .bold))
                .foregroundColor(theme.text)
            Spacer()
            Button {
                offtime.alertBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(theme.dim)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .vintagePanel(theme, color: theme.accent, lit: true)
    }

    // MARK: - Grade Principal (Ícones grandes, mínimo de texto, "?" em cada card)

    private func gridView(_ theme: Theme) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 18)], spacing: 18) {
                OFFGridCard(
                    theme: theme,
                    title: "Temporizador",
                    badge: offtime.running || offtime.paused ? offtime.clockText : nil,
                    symbol: "timer",
                    color: theme.primary,
                    active: offtime.running || offtime.paused,
                    helpText: "Programe uma contagem regressiva para avisar, ativar Blackout, desligar ou reiniciar o Mac com segurança."
                ) {
                    offtime.page = .timer
                }

                OFFGridCard(
                    theme: theme,
                    title: "Safe Shutdown",
                    badge: offtime.ejectReady ? "PRONTO" : nil,
                    symbol: "externaldrive.badge.checkmark",
                    color: theme.secondary,
                    active: offtime.ejecting || offtime.ejectReady,
                    helpText: "Ejeta HDs e SSDs externos sem forçar antes de liberar o desligamento ou reinício do Mac."
                ) {
                    offtime.page = .safeShutdown
                }

                OFFGridCard(
                    theme: theme,
                    title: "Smart Finish",
                    badge: offtime.smartWaiting ? "ATIVO" : nil,
                    symbol: "play.rectangle.on.rectangle",
                    color: theme.accent,
                    active: offtime.smartWaiting,
                    helpText: "Monitora um aplicativo ou PID e executa aviso, desligamento ou reinício quando ele encerrar."
                ) {
                    offtime.refreshRunningApps()
                    offtime.page = .smartFinish
                }

                OFFGridCard(
                    theme: theme,
                    title: "Blackout",
                    badge: offtime.blackoutActive ? "ATIVO" : nil,
                    symbol: "moon.fill",
                    color: theme.danger,
                    active: offtime.blackoutActive,
                    helpText: "Tela 100% preta (#000000) com mouse oculto, sem desligar os hubs USB. Mexa o mouse para restaurar."
                ) {
                    offtime.page = .blackScreen
                }

                OFFGridCard(
                    theme: theme,
                    title: "Smart Alert",
                    badge: offtime.warned ? "60s" : nil,
                    symbol: "bell.badge.fill",
                    color: theme.primary,
                    active: offtime.warned,
                    helpText: "Controle de último minuto para adiar (+5 min) ou cancelar um desligamento/reinício agendado."
                ) {
                    offtime.page = .smartAlert
                }
            }
            .padding(.top, 6)
        }
    }

    // MARK: - Subpáginas

    @ViewBuilder
    private func subpageView(_ theme: Theme) -> some View {
        switch offtime.page {
        case .grid:
            EmptyView()
        case .timer:
            timerPage(theme)
        case .safeShutdown:
            safeShutdownPage(theme)
        case .smartFinish:
            smartFinishPage(theme)
        case .blackScreen:
            blackoutPage(theme)
        case .smartAlert:
            smartAlertPage(theme)
        }
    }

    // MARK: - 1. Temporizador

    private func timerPage(_ theme: Theme) -> some View {
        HStack(spacing: 20) {
            // Esquerda: Relógio circular grande + campos H/M/S + botões
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(theme.dim.opacity(0.22), lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: offtime.progressFraction)
                        .stroke(theme.primary, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .neonGlow(theme.primary, radius: 6)
                    VStack(spacing: 6) {
                        Text(offtime.clockText)
                            .font(.mono(42, .black))
                            .foregroundColor(theme.text)
                        Text(offtime.stateLabel)
                            .font(.arcade(11, .bold))
                            .foregroundColor(theme.primary)
                    }
                }
                .frame(width: 230, height: 230)

                HStack(spacing: 12) {
                    timeStepper(theme, label: "H", value: $offtime.hours, range: 0...99)
                    timeStepper(theme, label: "M", value: $offtime.minutes, range: 0...59)
                    timeStepper(theme, label: "S", value: $offtime.seconds, range: 0...59)
                }
                .disabled(offtime.isBusy)

                VStack(spacing: 10) {
                    Button {
                        offtime.startTimer()
                    } label: {
                        Label("Iniciar", systemImage: "play.fill")
                            .font(.mono(15, .black))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true, big: true))
                    .disabled(offtime.isBusy)

                    HStack(spacing: 10) {
                        Button {
                            offtime.togglePause()
                        } label: {
                            Label(offtime.paused ? "Continuar" : "Pausar", systemImage: offtime.paused ? "play.fill" : "pause.fill")
                                .font(.mono(13, .bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                        .disabled(!(offtime.running || offtime.paused) || offtime.ejecting)

                        Button {
                            offtime.cancelAll()
                        } label: {
                            Label("Cancelar", systemImage: "xmark")
                                .font(.mono(13, .bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.danger))
                        .disabled(!offtime.isBusy)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .vintagePanel(theme, color: theme.primary, lit: offtime.running)

            // Direita: Ação ao finalizar (grade 2x2 de botões grandes)
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Ao finalizar")
                        .font(.mono(16, .black))
                        .foregroundColor(theme.text)
                    HelpButton(theme: theme, text: "Escolha o que acontece quando a contagem zera. 'Apenas avisar' é o modo seguro para testar.", compact: true)
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(OFFPowerAction.allCases) { act in
                        let selected = offtime.selectedAction == act
                        Button {
                            SoundFX.shared.play(.click)
                            offtime.selectedAction = act
                        } label: {
                            VStack(spacing: 10) {
                                Image(systemName: act.symbol)
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundColor(selected ? theme.primary : theme.dim)
                                Text(act.title)
                                    .font(.mono(13, .bold))
                                    .foregroundColor(selected ? theme.text : theme.dim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 22)
                            .vintagePanel(theme, color: selected ? theme.primary : theme.dim, lit: selected)
                        }
                        .buttonStyle(.plain)
                        .disabled(offtime.isBusy)
                    }
                }

                Toggle(isOn: $offtime.blackoutOnStart) {
                    HStack(spacing: 8) {
                        Image(systemName: "moon.fill")
                            .foregroundColor(theme.secondary)
                        Text("Blackout ao iniciar")
                            .font(.mono(13, .bold))
                            .foregroundColor(theme.text)
                    }
                }
                .toggleStyle(.switch)
                .disabled(offtime.isBusy || offtime.selectedAction == .notify)
                .padding(.top, 6)

                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .vintagePanel(theme, color: theme.secondary)
        }
    }

    private func timeStepper(_ theme: Theme, label: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(spacing: 6) {
            Text(label)
                .font(.arcade(10, .bold))
                .foregroundColor(theme.dim)
            HStack(spacing: 6) {
                Button("-") {
                    value.wrappedValue = value.wrappedValue > range.lowerBound ? value.wrappedValue - 1 : range.upperBound
                }
                .buttonStyle(NeonButtonStyle(color: theme.dim))

                Text(String(format: "%02d", value.wrappedValue))
                    .font(.mono(20, .black))
                    .foregroundColor(theme.text)
                    .frame(width: 38)

                Button("+") {
                    value.wrappedValue = value.wrappedValue < range.upperBound ? value.wrappedValue + 1 : range.lowerBound
                }
                .buttonStyle(NeonButtonStyle(color: theme.dim))
            }
        }
        .padding(10)
        .vintagePanel(theme, color: theme.dim)
    }

    // MARK: - 2. Safe Shutdown

    private func safeShutdownPage(_ theme: Theme) -> some View {
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                CRTIcon(theme: theme, symbol: "externaldrive.badge.checkmark", color: theme.secondary, size: 76, lit: offtime.ejectReady)

                VStack(alignment: .leading, spacing: 6) {
                    Text(offtime.diskStatus)
                        .font(.mono(15, .black))
                        .foregroundColor(offtime.diskError != nil ? theme.danger : theme.text)

                    HStack(spacing: 10) {
                        Button {
                            offtime.refreshExternalDisks()
                        } label: {
                            Label(offtime.scanningDisks ? "Buscando…" : "Atualizar HDs", systemImage: "arrow.clockwise")
                                .font(.mono(12, .bold))
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.dim))
                        .disabled(offtime.scanningDisks || offtime.ejecting)

                        HelpButton(theme: theme, text: "Escolha 'Ejetar todos' para preparar o desligamento completo, ou 'Selecionar HD' para ejetar apenas os discos que você marcar.", compact: true)
                    }
                }
                Spacer()
            }

            // Duas opções principais: Ejetar todos os HDs ou Selecionar HD
            HStack(spacing: 12) {
                Button {
                    SoundFX.shared.play(.click)
                    selectDiskMode = false
                } label: {
                    Label("Ejetar todos", systemImage: "eject.circle.fill")
                        .font(.mono(13, .black))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: !selectDiskMode))
                .disabled(offtime.isBusy)

                Button {
                    SoundFX.shared.play(.click)
                    selectDiskMode = true
                } label: {
                    Label("Selecionar HD", systemImage: "checklist")
                        .font(.mono(13, .black))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: selectDiskMode))
                .disabled(offtime.isBusy)
            }

            // Grade de HDs/SSDs externos conectados
            if offtime.externalDisks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "externaldrive.fill.badge.checkmark")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundColor(theme.dim)
                    Text("Nenhum HD/SSD externo conectado")
                        .font(.mono(13, .bold))
                        .foregroundColor(theme.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                        ForEach(offtime.externalDisks) { disk in
                            let isSelected = !selectDiskMode || offtime.selectedDiskIDs.contains(disk.id)
                            let accentColor = selectDiskMode ? theme.accent : theme.secondary
                            Button {
                                guard selectDiskMode else { return }
                                SoundFX.shared.play(.click)
                                offtime.toggleDiskSelection(disk.id)
                            } label: {
                                VStack(spacing: 10) {
                                    HStack {
                                        Text(disk.id.uppercased())
                                            .font(.arcade(9, .heavy))
                                            .foregroundColor(theme.dim)
                                        Spacer()
                                        if selectDiskMode {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundColor(isSelected ? accentColor : theme.dim)
                                        }
                                    }

                                    Image(systemName: "externaldrive.fill")
                                        .font(.system(size: 40, weight: .bold))
                                        .foregroundColor(isSelected ? accentColor : theme.dim)
                                        .neonGlow(isSelected ? accentColor : .clear, radius: 6)

                                    Text(disk.name)
                                        .font(.mono(13, .black))
                                        .foregroundColor(isSelected ? theme.text : theme.dim)
                                        .lineLimit(1)

                                    if disk.sizeBytes > 0 {
                                        Text(formatBytes(disk.sizeBytes))
                                            .font(.mono(11, .bold))
                                            .foregroundColor(theme.dim)
                                    }
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity)
                                .vintagePanel(theme, color: isSelected ? accentColor : theme.dim, lit: isSelected)
                            }
                            .buttonStyle(.plain)
                            .disabled(offtime.isBusy)
                        }
                    }
                    .padding(4)
                }
            }

            HStack(spacing: 14) {
                if selectDiskMode {
                    Button {
                        offtime.ejectSelectedManual()
                    } label: {
                        Label("1 · Ejetar selecionados (\(offtime.selectedDiskIDs.count))", systemImage: "eject.fill")
                            .font(.mono(15, .black))
                            .frame(minWidth: 250)
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: !offtime.ejectReady, big: true))
                    .disabled(offtime.isBusy || offtime.selectedDiskIDs.isEmpty || offtime.externalDisks.isEmpty)
                } else {
                    Button {
                        offtime.ejectManual()
                    } label: {
                        Label("1 · Ejetar todos os HDs", systemImage: "eject.fill")
                            .font(.mono(15, .black))
                            .frame(minWidth: 230)
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: !offtime.ejectReady, big: true))
                    .disabled(offtime.isBusy)
                }

                if offtime.ejectReady {
                    Button {
                        offtime.executeManualPower(.shutdown)
                    } label: {
                        Label("2 · Desligar", systemImage: "power")
                            .font(.mono(15, .black))
                            .frame(minWidth: 165)
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true, big: true))
                    .disabled(offtime.isBusy)

                    Button {
                        offtime.executeManualPower(.restart)
                    } label: {
                        Label("2 · Reiniciar", systemImage: "arrow.clockwise")
                            .font(.mono(15, .black))
                            .frame(minWidth: 165)
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: true, big: true))
                    .disabled(offtime.isBusy)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .vintagePanel(theme, color: theme.secondary, lit: offtime.ejectReady)
        .onAppear { offtime.refreshExternalDisks() }
    }

    // MARK: - 3. Smart Finish

    private func smartFinishPage(_ theme: Theme) -> some View {
        VStack(spacing: 20) {
            HStack(spacing: 18) {
                CRTIcon(theme: theme, symbol: "play.rectangle.on.rectangle", color: theme.accent, size: 84, lit: offtime.smartWaiting)

                VStack(alignment: .leading, spacing: 8) {
                    Text(offtime.smartStatus)
                        .font(.mono(16, .black))
                        .foregroundColor(theme.text)
                    HStack(spacing: 10) {
                        Button {
                            offtime.refreshRunningApps()
                        } label: {
                            Label("Atualizar lista", systemImage: "arrow.clockwise")
                                .font(.mono(12, .bold))
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.dim))
                        .disabled(offtime.isBusy)

                        HelpButton(theme: theme, text: "Escolha um app da lista ou digite o PID de um renderizador em segundo plano. Ao encerrar, executa a ação escolhida.", compact: true)
                    }
                }
                Spacer()
            }

            HStack(spacing: 14) {
                Picker("App", selection: $offtime.selectedAppPID) {
                    ForEach(offtime.runningApps) { appItem in
                        Text("\(appItem.name) (PID \(appItem.pid))").tag(appItem.pid)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(offtime.isBusy || !offtime.manualPIDText.trimmingCharacters(in: .whitespaces).isEmpty)

                TextField("PID opcional", text: $offtime.manualPIDText)
                    .textFieldStyle(.roundedBorder)
                    .font(.mono(13, .bold))
                    .frame(width: 150)
                    .disabled(offtime.isBusy)
            }

            HStack(spacing: 12) {
                ForEach([OFFPowerAction.notify, .shutdown, .restart]) { act in
                    let selected = offtime.smartAction == act
                    Button {
                        SoundFX.shared.play(.click)
                        offtime.smartAction = act
                    } label: {
                        Label(act.title, systemImage: act.symbol)
                            .font(.mono(13, .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NeonButtonStyle(color: selected ? theme.accent : theme.dim, prominent: selected))
                    .disabled(offtime.isBusy)
                }
            }

            Spacer()

            HStack(spacing: 14) {
                Button {
                    offtime.startSmartFinish()
                } label: {
                    Label("Iniciar monitoramento", systemImage: "eye.fill")
                        .font(.mono(15, .black))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: true, big: true))
                .disabled(offtime.isBusy)

                if offtime.smartWaiting {
                    Button {
                        offtime.cancelAll()
                    } label: {
                        Label("Cancelar", systemImage: "xmark")
                            .font(.mono(15, .black))
                            .frame(minWidth: 160)
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.danger, big: true))
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .vintagePanel(theme, color: theme.accent, lit: offtime.smartWaiting)
    }

    // MARK: - 4. Blackout Total

    private func blackoutPage(_ theme: Theme) -> some View {
        VStack(spacing: 24) {
            Spacer()

            CRTIcon(theme: theme, symbol: "moon.fill", color: theme.danger, size: 120, lit: offtime.blackoutActive)

            HStack(spacing: 8) {
                Text("Blackout Total")
                    .font(.mono(22, .black))
                    .foregroundColor(theme.text)
                HelpButton(theme: theme, text: "Preto absoluto (#000000) em todos os monitores com mouse oculto. Mexa o mouse, clique ou aperte qualquer tecla para restaurar.", compact: true)
            }

            Button {
                offtime.activateBlackout()
            } label: {
                Label("Ativar Blackout Agora", systemImage: "moon.fill")
                    .font(.mono(16, .black))
                    .frame(minWidth: 280)
            }
            .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true, big: true))
            .disabled(offtime.ejecting || offtime.blackoutActive)

            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .vintagePanel(theme, color: theme.danger, lit: offtime.blackoutActive)
    }

    // MARK: - 5. Smart Alert

    private func smartAlertPage(_ theme: Theme) -> some View {
        VStack(spacing: 24) {
            Spacer()

            CRTIcon(theme: theme, symbol: "bell.badge.fill", color: theme.primary, size: 112, lit: offtime.warned)

            Text(offtime.running ? offtime.clockText : "Sem alertas ativos")
                .font(.mono(36, .black))
                .foregroundColor(theme.text)

            HStack(spacing: 16) {
                Button {
                    offtime.delayFiveMinutes()
                } label: {
                    Label("Adiar +5 min", systemImage: "clock.arrow.circlepath")
                        .font(.mono(15, .black))
                        .frame(minWidth: 210)
                }
                .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true, big: true))
                .disabled(!(offtime.running && offtime.selectedAction.isPowerOff && !offtime.ejecting))

                Button {
                    offtime.cancelAll()
                } label: {
                    Label("Cancelar ação", systemImage: "xmark")
                        .font(.mono(15, .black))
                        .frame(minWidth: 210)
                }
                .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true, big: true))
                .disabled(!offtime.isBusy)
            }

            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .vintagePanel(theme, color: theme.primary, lit: offtime.warned)
    }
}

// MARK: - Card da grade do OFFTime (ícone grande + título curto + "?")

private struct OFFGridCard: View {
    let theme: Theme
    let title: String
    var badge: String? = nil
    let symbol: String
    let color: Color
    var active: Bool = false
    let helpText: String
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                SoundFX.shared.play(.click)
                action()
            } label: {
                VStack(spacing: 14) {
                    CRTIcon(theme: theme, symbol: symbol, color: color, size: 76, lit: hover || active)
                    Text(title)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundColor(theme.text)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, 16)
                .vintagePanel(theme, color: color, lit: hover || active)
                .scaleEffect(hover ? 1.02 : 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { h in
                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) { hover = h }
                if h { SoundFX.shared.play(.hover, minInterval: 0.08) }
            }

            HStack(spacing: 6) {
                if let badge {
                    Text(badge)
                        .font(.arcade(9, .heavy))
                        .foregroundColor(theme.background)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(color))
                }
                HelpButton(theme: theme, text: helpText, compact: true)
            }
            .padding(12)
        }
    }
}
