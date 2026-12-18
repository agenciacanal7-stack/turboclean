import SwiftUI
import AppKit
import IOKit.pwr_mgt
import CoreServices
import UserNotifications

// MARK: - Modelos do OFFTime

enum OFFTimePage: String, CaseIterable, Identifiable {
    case grid
    case timer
    case safeShutdown
    case smartFinish
    case blackScreen
    case smartAlert

    var id: String { rawValue }
}

enum OFFPowerAction: String, CaseIterable, Identifiable {
    case notify
    case blackout
    case shutdown
    case restart

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notify: return "Apenas avisar"
        case .blackout: return "Blackout"
        case .shutdown: return "Desligar"
        case .restart: return "Reiniciar"
        }
    }

    var symbol: String {
        switch self {
        case .notify: return "bell.fill"
        case .blackout: return "moon.fill"
        case .shutdown: return "power"
        case .restart: return "arrow.clockwise"
        }
    }

    var isPowerOff: Bool {
        self == .shutdown || self == .restart
    }
}

struct OFFRunningApp: Identifiable, Hashable {
    let pid: Int32
    let name: String
    var id: Int32 { pid }
}

struct OFFExternalDisk: Identifiable, Hashable {
    let id: String
    let name: String
    let sizeBytes: Int64
}

// MARK: - Janela de Blackout Total (#000000 puro)

private final class BlackoutWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Motor do OFFTime

@MainActor
final class OFFTimeStore: ObservableObject {
    static let shared = OFFTimeStore()

    // Navegação interna
    @Published var page: OFFTimePage = .grid

    // Temporizador
    @Published var hours: Int = 1
    @Published var minutes: Int = 0
    @Published var seconds: Int = 0
    @Published var selectedAction: OFFPowerAction = .notify
    @Published var blackoutOnStart: Bool = false

    @Published var running: Bool = false
    @Published var paused: Bool = false
    @Published var totalSeconds: Int = 3600
    @Published var remainingSeconds: Int = 3600
    @Published var progressFraction: Double = 1.0
    @Published var warned: Bool = false

    // Safe Shutdown
    @Published var externalDisks: [OFFExternalDisk] = []
    @Published var selectedDiskIDs: Set<String> = []
    @Published var scanningDisks: Bool = false
    @Published var ejecting: Bool = false
    @Published var ejectReady: Bool = false
    @Published var diskStatus: String = "Aguardando verificação"
    @Published var diskError: String? = nil

    // Smart Finish
    @Published var runningApps: [OFFRunningApp] = []
    @Published var selectedAppPID: Int32 = 0
    @Published var manualPIDText: String = ""
    @Published var smartAction: OFFPowerAction = .notify
    @Published var smartWaiting: Bool = false
    @Published var watchedName: String = ""
    @Published var watchedPID: Int32 = 0
    @Published var smartStatus: String = "Nenhum processo"

    // Black Screen (Blackout Total)
    @Published var blackoutActive: Bool = false

    // Mensagem curta de estado / alerta
    @Published var statusLine: String = "Pronto"
    @Published var alertBanner: String? = nil

    // Internos
    private var deadlineUptime: TimeInterval = 0
    private var ticker: Timer?
    private var smartChecking: Bool = false
    private var nextSmartCheck: TimeInterval = 0
    private var watchedStamp: String = ""

    private var autoPowerAction: OFFPowerAction? = nil
    private var abortPowerAction: Bool = false

    private var systemAssertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0
    private var blackWindows: [NSWindow] = []
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var blackoutStartedAt: TimeInterval = 0
    private var terminating: Bool = false
    private var cursorHidden: Bool = false

    init() {
        refreshRunningApps()
    }

    /// Liga o timer de 0.25s somente enquanto há contagem, monitoramento ou Blackout ativo.
    private func updateTicker() {
        let needsTicker = running || smartWaiting || blackoutActive
        if needsTicker && ticker == nil {
            let t = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            ticker = t
        } else if !needsTicker, let t = ticker {
            t.invalidate()
            ticker = nil
        }
    }

    // MARK: - Formatação

    var clockText: String {
        let value = (running || paused) ? remainingSeconds : configuredSeconds
        return Self.formatClock(value)
    }

    var configuredSeconds: Int {
        max(0, min(99, hours) * 3600 + min(59, minutes) * 60 + min(59, seconds))
    }

    static func formatClock(_ total: Int) -> String {
        let s = max(0, total)
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }

    var isBusy: Bool {
        running || paused || smartWaiting || ejecting
    }

    var stateLabel: String {
        if ejecting { return "EJETANDO DISCOS" }
        if smartWaiting { return "MONITORANDO" }
        if running {
            if selectedAction.isPowerOff && remainingSeconds <= 60 {
                return selectedAction == .restart ? "REINÍCIO PRÓXIMO" : "DESLIGAMENTO PRÓXIMO"
            }
            return "EM CONTAGEM"
        }
        if paused { return "PAUSADO" }
        if blackoutActive { return "BLACKOUT ATIVO" }
        return "PRONTO"
    }

    // MARK: - Assertions internas (sem expor Keep Awake)

    private func ensureSystemAwake() -> Bool {
        if systemAssertion != 0 { return true }
        var id: IOPMAssertionID = 0
        let err = IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoIdleSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "TurboClean OFFTime: tarefa ativa" as CFString,
            &id
        )
        if err != kIOReturnSuccess {
            alertBanner = "Não foi possível manter o Mac acordado."
            return false
        }
        systemAssertion = id
        return true
    }

    private func releaseAssertionsIfIdle() {
        if !running && !paused && !blackoutActive && !ejecting && !smartWaiting && systemAssertion != 0 {
            IOPMAssertionRelease(systemAssertion)
            systemAssertion = 0
        }
    }

    func shutdownCleanup() {
        terminating = true
        restoreBlackout()
        running = false
        paused = false
        smartWaiting = false
        if displayAssertion != 0 {
            IOPMAssertionRelease(displayAssertion)
            displayAssertion = 0
        }
        if systemAssertion != 0 {
            IOPMAssertionRelease(systemAssertion)
            systemAssertion = 0
        }
        ticker?.invalidate()
        ticker = nil
    }

    // MARK: - Temporizador

    func startTimer() {
        guard !isBusy else { return }
        let secs = configuredSeconds
        guard secs > 0 else {
            alertBanner = "Defina um tempo maior que zero."
            return
        }

        if selectedAction.isPowerOff {
            let actionName = selectedAction == .restart ? "reiniciar" : "desligar"
            guard confirmDialog(
                title: "Programar \(actionName)?" ,
                body: "Ao terminar, o TurboClean ejetará os discos físicos externos sem forçar. Se algum falhar, a ação será bloqueada.",
                okTitle: "Programar"
            ) else { return }
        }

        guard ensureSystemAwake() else { return }

        ejectReady = false
        warned = false
        alertBanner = nil
        totalSeconds = secs
        remainingSeconds = secs
        progressFraction = 1.0
        deadlineUptime = ProcessInfo.processInfo.systemUptime + Double(secs)
        running = true
        paused = false
        statusLine = "Contagem ativa"
        updateTicker()

        SoundFX.shared.play(.click)
        notify(title: "OFFTime iniciado", body: "Tempo restante: \(Self.formatClock(secs))")

        if blackoutOnStart && selectedAction != .notify {
            activateBlackout()
        }
    }

    func togglePause() {
        guard !ejecting else { return }
        if running {
            remainingSeconds = max(0, Int(ceil(deadlineUptime - ProcessInfo.processInfo.systemUptime)))
            running = false
            paused = true
            statusLine = "Pausado"
        } else if paused {
            deadlineUptime = ProcessInfo.processInfo.systemUptime + Double(remainingSeconds)
            paused = false
            running = true
            statusLine = "Contagem ativa"
        }
        updateTicker()
        SoundFX.shared.play(.click)
    }

    func cancelAll() {
        if ejecting {
            if autoPowerAction != nil {
                abortPowerAction = true
                statusLine = "Ação cancelada (ejeção em andamento)"
            }
            return
        }
        smartWaiting = false
        smartStatus = "Cancelado"
        running = false
        paused = false
        warned = false
        remainingSeconds = configuredSeconds
        totalSeconds = max(1, configuredSeconds)
        progressFraction = 1.0
        alertBanner = nil
        restoreBlackout()
        statusLine = "Pronto"
        updateTicker()
        releaseAssertionsIfIdle()
        SoundFX.shared.play(.click)
    }

    func delayFiveMinutes() {
        guard running, selectedAction.isPowerOff, !ejecting else { return }
        deadlineUptime += 300
        let newLeft = max(0, Int(ceil(deadlineUptime - ProcessInfo.processInfo.systemUptime)))
        totalSeconds = max(totalSeconds, newLeft)
        remainingSeconds = newLeft
        warned = false
        alertBanner = nil
        statusLine = "Adiado +5 min"
        SoundFX.shared.play(.click)
        notify(title: "OFFTime adiado", body: "Mais 5 minutos adicionados.")
    }

    private func tick() {
        // Plano B para sair do blackout: não depende de permissões nem de janela ativa.
        if blackoutActive, ProcessInfo.processInfo.systemUptime - blackoutStartedAt > 0.8 {
            let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel, .leftMouseDragged]
            let idle = types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 99
            if idle < 0.6 { restoreBlackout() }
        }
        if smartWaiting {
            pollSmartFinish()
        }
        guard running else { return }

        let now = ProcessInfo.processInfo.systemUptime
        var delta = deadlineUptime - now
        let left = max(0, Int(ceil(delta)))
        remainingSeconds = left
        progressFraction = totalSeconds > 0 ? max(0, min(1, delta / Double(totalSeconds))) : 0

        // Smart Alert: 60s antes (mínimo 15s para contagens curtas)
        if selectedAction.isPowerOff && !warned && left <= 60 {
            if delta < 15 {
                deadlineUptime = now + 15
                delta = 15
                remainingSeconds = 15
            }
            warned = true
            restoreBlackout()
            page = .smartAlert
            let verb = selectedAction == .restart ? "Reinício" : "Desligamento"
            alertBanner = "\(verb) em breve — adie +5 min ou cancele."
            statusLine = "\(verb) próximo"
            NSApp.activate(ignoringOtherApps: true)
            SoundFX.shared.play(.error)
            notify(title: "\(verb) próximo", body: "Falta menos de 1 minuto. Abra o TurboClean para adiar ou cancelar.")
        }

        if delta > 0 { return }

        running = false
        paused = false
        progressFraction = 0

        switch selectedAction {
        case .shutdown, .restart:
            restoreBlackout()
            ejectDisks(automaticAction: selectedAction)
        case .blackout:
            activateBlackout()
            statusLine = "Blackout ativo"
        case .notify:
            restoreBlackout()
            statusLine = "Tempo concluído"
            alertBanner = "Temporizador concluído (modo apenas avisar)."
            SoundFX.shared.play(.success)
            notify(title: "OFFTime concluído", body: "O temporizador terminou. Nenhuma ação de energia foi executada.")
            NSApp.activate(ignoringOtherApps: true)
        }
        updateTicker()
        releaseAssertionsIfIdle()
    }

    // MARK: - Blackout Total (#000000 + oculta mouse + sai ao mexer mouse)

    func activateBlackout() {
        if blackoutActive { return }
        guard !NSScreen.screens.isEmpty else { return }
        guard ensureSystemAwake() else { return }

        var dispID: IOPMAssertionID = 0
        let err = IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "TurboClean OFFTime: Blackout" as CFString,
            &dispID
        )
        guard err == kIOReturnSuccess else {
            alertBanner = "Não foi possível manter os monitores ativos para o Blackout."
            releaseAssertionsIfIdle()
            return
        }

        displayAssertion = dispID
        blackoutActive = true
        blackoutStartedAt = ProcessInfo.processInfo.systemUptime
        statusLine = "Blackout ativo"
        updateTicker()

        NSApp.activate(ignoringOtherApps: true)

        let maxLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
        for screen in NSScreen.screens {
            let frame = screen.frame
            let win = BlackoutWindow(
                contentRect: frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            win.isReleasedWhenClosed = false
            win.isOpaque = true
            win.backgroundColor = .black
            win.hasShadow = false
            win.level = maxLevel
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            win.ignoresMouseEvents = false
            win.acceptsMouseMovedEvents = true

            let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.black.cgColor
            win.contentView = view
            win.setFrame(frame, display: true)
            win.orderFrontRegardless()
            blackWindows.append(win)
        }

        if let first = blackWindows.first {
            first.makeKeyAndOrderFront(nil)
        }

        if !cursorHidden {
            NSCursor.hide()
            cursorHidden = true
        }

        // Força máxima em TODOS os monitores: Gamma 0 + brilho nativo 0 + DDC/CI brilho/contraste 0.
        DDCController.dimAllDisplaysAsync()

        installBlackoutMonitors()
    }

    func restoreBlackout() {
        removeBlackoutMonitors()

        if cursorHidden {
            NSCursor.unhide()
            cursorHidden = false
        }

        for win in blackWindows {
            win.orderOut(nil)
            win.close()
        }
        blackWindows.removeAll()

        if displayAssertion != 0 {
            IOPMAssertionRelease(displayAssertion)
            displayAssertion = 0
        }

        if blackoutActive {
            blackoutActive = false
            if !running && !paused && !smartWaiting && !ejecting {
                statusLine = "Pronto"
            }
            updateTicker()
            releaseAssertionsIfIdle()

            if terminating {
                DDCController.restoreAllDisplaysBlocking()
            } else {
                DDCController.restoreAllDisplaysAsync()
            }
        }
    }

    private func installBlackoutMonitors() {
        removeBlackoutMonitors()
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]

        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleWakeEvent(event)
            return event
        }
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor in
                self?.handleWakeEvent(event)
            }
        }
    }

    private func removeBlackoutMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
    }

    private func handleWakeEvent(_ event: NSEvent) {
        guard blackoutActive else { return }
        if event.type == .mouseMoved || event.type == .scrollWheel {
            // Pequena janela de 0.7s ao ativar para evitar saída acidental pelo clique inicial
            if ProcessInfo.processInfo.systemUptime - blackoutStartedAt < 0.7 {
                return
            }
        }
        restoreBlackout()
    }

    // MARK: - Safe Shutdown (Ejeção normal + bloqueio de boot/app + Desligar/Reiniciar)

    func refreshExternalDisks() {
        guard !scanningDisks, !ejecting else { return }
        scanningDisks = true
        diskError = nil

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let appVolumeMount = Self.volumePathForApp()
            let disks = Self.detectSafeExternalDiskDetails(appVolumeMount: appVolumeMount)

            Task { @MainActor in
                guard let self else { return }
                self.scanningDisks = false
                if let disks {
                    self.externalDisks = disks
                    let validIDs = Set(disks.map(\.id))
                    let kept = self.selectedDiskIDs.intersection(validIDs)
                    self.selectedDiskIDs = kept.isEmpty ? validIDs : kept
                    if !self.ejecting {
                        if disks.isEmpty {
                            self.diskStatus = "Nenhum HD/SSD externo conectado."
                        } else {
                            self.diskStatus = "\(disks.count) disco(s) externo(s) conectado(s)."
                        }
                    }
                } else {
                    self.externalDisks = []
                    self.selectedDiskIDs = []
                    self.diskError = "Não foi possível listar os discos externos."
                    self.diskStatus = self.diskError ?? ""
                }
            }
        }
    }

    func toggleDiskSelection(_ id: String) {
        if selectedDiskIDs.contains(id) {
            selectedDiskIDs.remove(id)
        } else {
            selectedDiskIDs.insert(id)
        }
    }

    func ejectManual() {
        guard !isBusy else { return }
        guard confirmDialog(
            title: "Ejetar todos os discos externos?",
            body: "Todos os HDs e SSDs físicos externos serão ejetados sem forçar. Feche arquivos nesses discos antes de continuar.",
            okTitle: "Ejetar todos"
        ) else { return }
        ejectDisks(automaticAction: nil, targetIDs: nil)
    }

    func ejectSelectedManual() {
        guard !isBusy else { return }
        let chosen = externalDisks.filter { selectedDiskIDs.contains($0.id) }
        guard !chosen.isEmpty else {
            diskError = "Selecione ao menos um disco para ejetar."
            return
        }
        let names = chosen.map(\.name).joined(separator: ", ")
        guard confirmDialog(
            title: "Ejetar discos selecionados?",
            body: "Serão ejetados sem forçar: \(names). Feche arquivos nesses discos antes de continuar.",
            okTitle: "Ejetar (\(chosen.count))"
        ) else { return }
        ejectDisks(automaticAction: nil, targetIDs: chosen.map(\.id))
    }

    func executeManualPower(_ action: OFFPowerAction) {
        guard ejectReady, !isBusy, action.isPowerOff else { return }
        let verb = action == .restart ? "Reiniciar o Mac?" : "Desligar o Mac?"
        guard confirmDialog(
            title: verb,
            body: "Os discos foram ejetados. O TurboClean verificará novamente se nenhum disco externo foi reconectado antes de prosseguir.",
            okTitle: action == .restart ? "Reiniciar" : "Desligar"
        ) else { return }

        abortPowerAction = false
        autoPowerAction = nil
        verifyAndRequestPower(action)
    }

    private func ejectDisks(automaticAction: OFFPowerAction?, targetIDs: [String]? = nil) {
        guard !ejecting else { return }
        autoPowerAction = automaticAction
        abortPowerAction = false
        ejectReady = false
        diskError = nil

        guard ensureSystemAwake() else { return }

        ejecting = true
        diskStatus = "Verificando discos externos…"
        statusLine = "Ejetando discos"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let appVolumeMount = Self.volumePathForApp()
            let detectedIDs = Self.detectSafeExternalDisks(appVolumeMount: appVolumeMount)

            var failure: String? = nil
            var ejectedCount = 0

            if detectedIDs == nil {
                failure = "Não foi possível listar os discos com segurança."
            } else if let detectedIDs {
                let idsToEject: [String]
                if let targetIDs {
                    let targetSet = Set(targetIDs)
                    idsToEject = detectedIDs.filter { targetSet.contains($0) }
                } else {
                    idsToEject = detectedIDs
                }

                for ident in idsToEject {
                    if failure != nil { break }
                    // Revalida imediatamente antes de ejetar
                    let current = Self.detectSafeExternalDisks(appVolumeMount: appVolumeMount)
                    guard let current, current.contains(ident) else {
                        failure = "A lista de discos mudou durante a operação. Tente novamente."
                        break
                    }
                    let (_, code) = Self.runProcess("/usr/sbin/diskutil", args: ["eject", ident])
                    if code != 0 {
                        failure = "\(ident) está ocupado ou recusou a ejeção. Feche arquivos em uso."
                        break
                    }
                    ejectedCount += 1
                }
            }

            let remainingDetails = Self.detectSafeExternalDiskDetails(appVolumeMount: appVolumeMount)
            let remainingIDs = remainingDetails?.map(\.id)
            let isPartialSelection = (targetIDs != nil && automaticAction == nil)

            if failure == nil && !isPartialSelection {
                if remainingIDs == nil || !(remainingIDs?.isEmpty ?? true) {
                    failure = "Ainda existem discos externos montados ou a verificação falhou."
                }
            } else if failure == nil && remainingDetails == nil {
                failure = "Falha ao confirmar os discos restantes."
            }

            let allClear = (failure == nil) && (remainingIDs?.isEmpty ?? false)

            Task { @MainActor in
                self.ejecting = false
                self.ejectReady = allClear
                self.diskError = failure
                if let remainingDetails {
                    self.externalDisks = remainingDetails
                    let valid = Set(remainingDetails.map(\.id))
                    self.selectedDiskIDs = self.selectedDiskIDs.intersection(valid)
                    if self.selectedDiskIDs.isEmpty { self.selectedDiskIDs = valid }
                }

                if let failure {
                    self.diskStatus = failure
                    self.statusLine = "Ação bloqueada"
                    self.alertBanner = failure
                    self.autoPowerAction = nil
                    SoundFX.shared.play(.error)
                    self.notify(title: "Safe Shutdown bloqueado", body: failure)
                    NSApp.activate(ignoringOtherApps: true)
                    self.releaseAssertionsIfIdle()
                } else {
                    if allClear {
                        self.diskStatus = ejectedCount == 0
                            ? "Nenhum disco externo conectado. Pronto para prosseguir."
                            : "\(ejectedCount) disco(s) ejetado(s) com segurança."
                    } else {
                        let remCount = remainingIDs?.count ?? 0
                        self.diskStatus = "\(ejectedCount) disco(s) ejetado(s). Ainda há \(remCount) externo(s) conectado(s)."
                    }
                    SoundFX.shared.play(.success)

                    if let action = automaticAction, !self.abortPowerAction {
                        self.verifyAndRequestPower(action)
                        return
                    } else if automaticAction != nil {
                        self.statusLine = "Ação cancelada (discos ejetados)"
                    } else {
                        self.statusLine = allClear ? "Discos ejetados" : "Ejeção parcial concluída"
                    }
                    self.autoPowerAction = nil
                    self.releaseAssertionsIfIdle()
                }
            }
        }
    }

    private func verifyAndRequestPower(_ action: OFFPowerAction) {
        guard ejectReady, !ejecting, action.isPowerOff else { return }
        ejecting = true
        statusLine = "Verificação final…"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let appVolumeMount = Self.volumePathForApp()
            let remaining = Self.detectSafeExternalDisks(appVolumeMount: appVolumeMount)

            Task { @MainActor in
                self.ejecting = false
                self.ejectReady = false
                self.autoPowerAction = nil

                if self.abortPowerAction {
                    self.statusLine = "Ação cancelada"
                } else if remaining == nil || !(remaining?.isEmpty ?? true) {
                    self.diskStatus = "Disco reconectado ou verificação indisponível. Ejete novamente."
                    self.diskError = self.diskStatus
                    self.statusLine = "Ação bloqueada"
                    SoundFX.shared.play(.error)
                    NSApp.activate(ignoringOtherApps: true)
                } else {
                    self.sendPowerAppleEvent(action)
                }
                self.releaseAssertionsIfIdle()
            }
        }
    }

    private func sendPowerAppleEvent(_ action: OFFPowerAction) {
        restoreBlackout()
        let eventID: AEEventID = (action == .restart) ? AEEventID(kAERestart) : AEEventID(kAEShutDown)
        var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: UInt32(kSystemProcess))
        var target = AEDesc()
        var event = AEDesc()
        var reply = AEDesc()

        var err: OSStatus = OSStatus(AECreateDesc(DescType(typeProcessSerialNumber), &psn, MemoryLayout<ProcessSerialNumber>.size, &target))
        if err == noErr {
            err = OSStatus(AECreateAppleEvent(AEEventClass(kCoreEventClass), eventID, &target, AEReturnID(kAutoGenerateReturnID), AETransactionID(kAnyTransactionID), &event))
        }
        if err == noErr {
            err = AESendMessage(&event, &reply, AESendMode(kAENoReply), Int(kAEDefaultTimeout))
        }
        AEDisposeDesc(&target)
        AEDisposeDesc(&event)
        AEDisposeDesc(&reply)

        if err != noErr {
            let msg = "O macOS recusou o comando (código \(err)). Use o menu Apple manualmente."
            diskError = msg
            alertBanner = msg
            statusLine = "Recusado pelo macOS"
            SoundFX.shared.play(.error)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            statusLine = action == .restart ? "Reiniciando macOS…" : "Desligando macOS…"
        }
    }

    // MARK: - Smart Finish

    func refreshRunningApps() {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier > 1 && $0.processIdentifier != selfPID && !$0.isTerminated && $0.activationPolicy == .regular }
            .map { OFFRunningApp(pid: $0.processIdentifier, name: $0.localizedName ?? "App") }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        runningApps = apps
        if !apps.contains(where: { $0.pid == selectedAppPID }) {
            selectedAppPID = apps.first?.pid ?? 0
        }
    }

    func startSmartFinish() {
        guard !isBusy else { return }

        let trimmedPID = manualPIDText.trimmingCharacters(in: .whitespacesAndNewlines)
        let pid: Int32
        let name: String

        if !trimmedPID.isEmpty {
            guard let parsed = Int32(trimmedPID), parsed > 1, parsed != ProcessInfo.processInfo.processIdentifier else {
                alertBanner = "PID inválido."
                return
            }
            pid = parsed
            name = "PID \(parsed)"
        } else if let chosen = runningApps.first(where: { $0.pid == selectedAppPID }) {
            pid = chosen.pid
            name = chosen.name
        } else {
            alertBanner = "Selecione um aplicativo ou informe um PID."
            return
        }

        let (stamp, code) = Self.processStartStamp(pid: pid)
        guard code == 0, !stamp.isEmpty else {
            alertBanner = "Processo não encontrado em execução."
            return
        }

        if smartAction.isPowerOff {
            let verb = smartAction == .restart ? "reiniciar" : "desligar"
            guard confirmDialog(
                title: "Autorizar \(verb) ao encerrar?",
                body: "O encerramento do processo não garante sucesso do trabalho. Quando o processo sair, haverá 60 segundos para adiar ou cancelar antes do Safe Shutdown.",
                okTitle: "Autorizar"
            ) else { return }
        }

        guard ensureSystemAwake() else { return }

        ejectReady = false
        watchedPID = pid
        watchedName = name
        watchedStamp = stamp
        smartWaiting = true
        nextSmartCheck = 0
        alertBanner = nil
        smartStatus = "Monitorando \(name) (PID \(pid))"
        statusLine = "Monitorando \(name)"
        updateTicker()
        SoundFX.shared.play(.click)
    }

    private func pollSmartFinish() {
        let now = ProcessInfo.processInfo.systemUptime
        if smartChecking || now < nextSmartCheck { return }
        nextSmartCheck = now + 5.0
        smartChecking = true

        let pid = watchedPID
        let expectedStamp = watchedStamp

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let (currentStamp, code) = Self.processStartStamp(pid: pid)
            Task { @MainActor in
                guard let self else { return }
                self.smartChecking = false
                guard self.smartWaiting, self.watchedPID == pid, self.watchedStamp == expectedStamp else { return }

                // Ainda rodando com o mesmo timestamp de início
                if code == 0 && currentStamp == expectedStamp { return }

                self.smartWaiting = false

                // Falha conservadora se o ps retornou erro inesperado
                if (code != 0 && code != 1) || (code == 0 && currentStamp.isEmpty) || (code == 1 && !currentStamp.isEmpty) {
                    self.smartStatus = "Não foi possível confirmar o estado do processo."
                    self.statusLine = "Falha na verificação"
                    self.updateTicker()
                    self.releaseAssertionsIfIdle()
                    return
                }

                self.smartStatus = "\(self.watchedName) encerrou."
                if self.smartAction.isPowerOff {
                    self.selectedAction = self.smartAction
                    self.totalSeconds = 60
                    self.remainingSeconds = 60
                    self.progressFraction = 1.0
                    self.deadlineUptime = ProcessInfo.processInfo.systemUptime + 60
                    self.running = true
                    self.paused = false
                    self.warned = true
                    self.page = .smartAlert
                    let verb = self.smartAction == .restart ? "Reinício" : "Desligamento"
                    self.alertBanner = "\(self.watchedName) encerrou. \(verb) em 60s."
                    self.statusLine = "\(verb) em 60s"
                    self.updateTicker()
                    SoundFX.shared.play(.error)
                    self.notify(title: "Smart Finish", body: "\(self.watchedName) encerrou. \(verb) em 60 segundos.")
                    NSApp.activate(ignoringOtherApps: true)
                } else {
                    self.statusLine = "Processo encerrado"
                    self.alertBanner = "\(self.watchedName) encerrou."
                    self.updateTicker()
                    SoundFX.shared.play(.success)
                    self.notify(title: "Smart Finish", body: "\(self.watchedName) encerrou.")
                    NSApp.activate(ignoringOtherApps: true)
                    self.releaseAssertionsIfIdle()
                }
            }
        }
    }

    // MARK: - Helpers de sistema (nonisolated)

    nonisolated private static func runProcess(_ path: String, args: [String]) -> (Data, Int32) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            return (Data(), -1)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (data, task.terminationStatus)
    }

    nonisolated private static func processStartStamp(pid: Int32) -> (String, Int32) {
        let (data, code) = runProcess("/bin/ps", args: ["-p", "\(pid)", "-o", "lstart="])
        let str = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (str, code)
    }

    nonisolated private static func diskPlist(_ args: [String]) -> [String: Any]? {
        let (data, code) = runProcess("/usr/sbin/diskutil", args: args)
        guard code == 0, !data.isEmpty else { return nil }
        let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return obj as? [String: Any]
    }

    nonisolated private static func volumePathForApp() -> String {
        let url = Bundle.main.bundleURL
        let vals = try? url.resourceValues(forKeys: [.volumeURLKey])
        return vals?.volume?.path ?? "/"
    }

    /// Detecta apenas discos físicos inteiros externos, bloqueando explicitamente mídia de boot e mídia onde o app está rodando.
    nonisolated private static func detectSafeExternalDisks(appVolumeMount: String) -> [String]? {
        detectSafeExternalDiskDetails(appVolumeMount: appVolumeMount)?.map(\.id)
    }

    nonisolated private static func detectSafeExternalDiskDetails(appVolumeMount: String) -> [OFFExternalDisk]? {
        guard let list = diskPlist(["list", "-plist", "external", "physical"]),
              let rows = list["AllDisksAndPartitions"] as? [[String: Any]] else {
            return nil
        }

        var safeDisks: [OFFExternalDisk] = []
        for row in rows {
            guard let ident = row["DeviceIdentifier"] as? String,
                  ident.range(of: "^disk[0-9]+$", options: .regularExpression) != nil,
                  let info = diskPlist(["info", "-plist", ident]) else {
                return nil
            }

            let isWhole = (info["Whole"] as? Bool) == true
            let isInternal = (info["Internal"] as? Bool) == true
            guard isWhole && !isInternal else { return nil }

            // Proteção P0: nunca ejetar disco que contenha "/" (boot externo) ou o próprio TurboClean.app
            if containsProtectedMount(row: row, appVolumeMount: appVolumeMount) {
                continue
            }

            let volNames = extractVolumeNames(row: row)
            let mediaName = (info["MediaName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName: String
            if !volNames.isEmpty {
                displayName = volNames.joined(separator: " / ")
            } else if let mediaName, !mediaName.isEmpty {
                displayName = mediaName
            } else {
                displayName = ident
            }

            let sizeBytes = (info["TotalSize"] as? Int64) ?? (row["Size"] as? Int64) ?? 0
            safeDisks.append(OFFExternalDisk(id: ident, name: displayName, sizeBytes: sizeBytes))
        }
        return safeDisks
    }

    nonisolated private static func extractVolumeNames(row: [String: Any]) -> [String] {
        var names: [String] = []
        if let apfs = row["APFSVolumes"] as? [[String: Any]] {
            for v in apfs {
                if let n = v["VolumeName"] as? String, !n.isEmpty, !names.contains(n) {
                    names.append(n)
                }
            }
        }
        if let parts = row["Partitions"] as? [[String: Any]] {
            for p in parts {
                if let n = p["VolumeName"] as? String, !n.isEmpty, !names.contains(n) {
                    names.append(n)
                }
            }
        }
        if let n = row["VolumeName"] as? String, !n.isEmpty, !names.contains(n) {
            names.append(n)
        }
        return names
    }

    nonisolated private static func containsProtectedMount(row: [String: Any], appVolumeMount: String) -> Bool {
        if let mp = row["MountPoint"] as? String {
            if mp == "/" || mp == appVolumeMount { return true }
        }
        if let parts = row["Partitions"] as? [[String: Any]] {
            for p in parts {
                if let mp = p["MountPoint"] as? String, (mp == "/" || mp == appVolumeMount) {
                    return true
                }
            }
        }
        if let apfs = row["APFSVolumes"] as? [[String: Any]] {
            for v in apfs {
                if let mp = v["MountPoint"] as? String, (mp == "/" || mp == appVolumeMount) {
                    return true
                }
            }
        }
        return false
    }

    private func confirmDialog(title: String, body: String, okTitle: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: okTitle)
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func notify(title: String, body: String) {
        SystemNotifier.shared.post(id: "offtime-\(UUID().uuidString)", title: title, body: body, section: .offtime)
    }
}
