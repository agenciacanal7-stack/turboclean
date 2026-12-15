import SwiftUI
import AppKit
import Darwin
import UserNotifications

// MARK: - P2 Vigia de travamento

/// Fica de olho, em segundo plano, em apps que travam o processador ou que não param de comer memória.
@MainActor
final class Watchdog: ObservableObject {
    static let shared = Watchdog()

    var enabled: Bool { UserDefaults.standard.object(forKey: "watchdogEnabled") as? Bool ?? true }

    private var timer: Timer?
    private var hot: [pid_t: (since: TimeInterval, lastNs: UInt64, lastTime: TimeInterval)] = [:]
    private var memStart: [pid_t: (bytes: UInt64, time: TimeInterval)] = [:]
    private var warned: [pid_t: TimeInterval] = [:]
    private lazy var timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard enabled else { return }
        let now = Date().timeIntervalSinceReferenceDate
        let me = ProcessInfo.processInfo.processIdentifier
        var alive: Set<pid_t> = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let pid = app.processIdentifier
            guard pid != me else { continue }
            alive.insert(pid)
            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard ok == 0 else { continue }
            let ns = UInt64(Double(usage.ri_user_time + usage.ri_system_time) * timebase)
            let name = app.localizedName ?? "Um app"

            // Processador: acima de 90% por mais de 60 segundos.
            if let h = hot[pid], now > h.lastTime {
                let cpu = Double(ns &- h.lastNs) / ((now - h.lastTime) * 1_000_000_000) * 100
                let since = cpu > 90 ? h.since : now
                hot[pid] = (since, ns, now)
                if cpu > 90, now - since > 60 { warn(app, pid: pid, now: now, text: "\(name) está travando o processador (\(Int(cpu))%) há mais de 1 minuto.") }
            } else {
                hot[pid] = (now, ns, now)
            }

            // Memória: cresceu mais de 1,5 GB em 10 minutos e já passa de 3 GB (vazamento).
            let mem = usage.ri_phys_footprint
            if let m = memStart[pid] {
                if now - m.time > 600 {
                    memStart[pid] = (mem, now)
                } else if mem > m.bytes + 1_500_000_000, mem > 3_000_000_000 {
                    warn(app, pid: pid, now: now, text: "\(name) não para de comer memória: já usa \(formatBytes(Int64(mem))).")
                    memStart[pid] = (mem, now)
                }
            } else {
                memStart[pid] = (mem, now)
            }
        }
        hot = hot.filter { alive.contains($0.key) }
        memStart = memStart.filter { alive.contains($0.key) }
    }

    private func warn(_ app: NSRunningApplication, pid: pid_t, now: TimeInterval, text: String) {
        if let last = warned[pid], now - last < 900 { return }
        warned[pid] = now
        SoundFX.shared.play(.error)
        HUDCenter.shared.show("VIGIA DE TRAVAMENTO", text + " Quer fechar?", symbol: "exclamationmark.triangle.fill", actionTitle: "Fechar app") {
            if !app.terminate() { app.forceTerminate() }
        }
        let content = UNMutableNotificationContent()
        content.title = "TurboClean: app pesado ⚠️"
        content.body = text + " Abra o TurboClean para fechar."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "watchdog-\(pid)", content: content, trigger: nil))
    }
}

// MARK: - P4 Previsão de disco cheio

@MainActor
final class DiskForecast: ObservableObject {
    static let shared = DiskForecast()

    struct Sample: Codable { let date: Date; let free: Int64 }
    @Published private(set) var samples: [Sample] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: "freeSamples"),
           let list = try? JSONDecoder().decode([Sample].self, from: data) { samples = list }
    }

    /// Guarda o espaço livre do disco do sistema (no máximo 1 amostra a cada 6 horas).
    func sample() {
        guard let root = VolumeInfo.load().first(where: { $0.isRoot }) else { return }
        if let last = samples.last, Date().timeIntervalSince(last.date) < 6 * 3600 { return }
        samples.append(Sample(date: Date(), free: root.free))
        samples = Array(samples.suffix(120))
        if let data = try? JSONEncoder().encode(samples) { UserDefaults.standard.set(data, forKey: "freeSamples") }
    }

    /// Dias até o disco encher, pela tendência dos últimos 30 dias. nil = não está enchendo (ou poucos dados).
    var daysUntilFull: Int? {
        let recent = samples.filter { Date().timeIntervalSince($0.date) < 30 * 86_400 }
        guard recent.count >= 3, let first = recent.first, let last = recent.last,
              last.date.timeIntervalSince(first.date) > 86_400 else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(first.date) / 86_400 }
        let ys = recent.map { Double($0.free) }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for i in xs.indices { num += (xs[i] - mx) * (ys[i] - my); den += (xs[i] - mx) * (xs[i] - mx) }
        guard den > 0 else { return nil }
        let slope = num / den // bytes por dia
        guard slope < -50_000_000 else { return nil } // enchendo pelo menos 50 MB/dia
        return max(0, Int(Double(last.free) / -slope))
    }

    var dailyChange: Int64? {
        let recent = samples.filter { Date().timeIntervalSince($0.date) < 30 * 86_400 }
        guard let f = recent.first, let l = recent.last else { return nil }
        let days = l.date.timeIntervalSince(f.date) / 86_400
        guard days >= 1 else { return nil }
        return Int64(Double(l.free - f.free) / days)
    }
}

struct ForecastCard: View {
    let theme: Theme
    @ObservedObject var forecast = DiskForecast.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 24, weight: .bold))
                .foregroundColor(color)
                .neonGlow(color, radius: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text("PREVISÃO DO DISCO").font(.mono(9, .bold)).foregroundColor(theme.dim)
                Text(title).font(.mono(13, .black)).foregroundColor(theme.text).lineLimit(2).minimumScaleFactor(0.7)
                if let c = forecast.dailyChange {
                    Text(c < 0 ? "Enchendo \(formatBytes(-c)) por dia" : "Ganhando \(formatBytes(c)) por dia")
                        .font(.mono(9)).foregroundColor(theme.dim)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .neonPanel(theme, color: color, glow: false)
        .help("O TurboClean anota o espaço livre todo dia e calcula quando o disco vai encher.")
        .onAppear { forecast.sample() }
    }

    private var title: String {
        if let d = forecast.daysUntilFull {
            return d < 1 ? "Enche HOJE!" : "Cheio em \(d) dia\(d == 1 ? "" : "s")"
        }
        return forecast.samples.count < 3 ? "Aprendendo seu uso…" : "Tranquilo: não está enchendo"
    }

    private var color: Color {
        guard let d = forecast.daysUntilFull else { return theme.primary }
        return d < 14 ? theme.danger : (d < 60 ? Color.yellow : theme.primary)
    }
}

// MARK: - E1 Salto para o hiperespaço

struct HyperspaceView: View {
    let theme: Theme
    var speed: Double = 1

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxR = hypot(size.width, size.height) / 2
                for i in 0..<160 {
                    let seed = Double(i) * 12.9898
                    let angle = (sin(seed) * 43758.5453).truncatingRemainder(dividingBy: 1) * 2 * .pi
                    let phase = ((cos(seed) * 23421.631).truncatingRemainder(dividingBy: 1) + 1)
                    let p = (phase + t * 0.6 * speed).truncatingRemainder(dividingBy: 1)
                    let r1 = maxR * pow(p, 2.2)
                    let r2 = maxR * pow(min(1, p + 0.08 * speed), 2.2)
                    var line = Path()
                    line.move(to: CGPoint(x: c.x + cos(angle) * r1, y: c.y + sin(angle) * r1))
                    line.addLine(to: CGPoint(x: c.x + cos(angle) * r2, y: c.y + sin(angle) * r2))
                    let color = i % 3 == 0 ? theme.secondary : (i % 3 == 1 ? theme.primary : Color.white)
                    ctx.stroke(line, with: .color(color.opacity(0.3 + p * 0.7)), lineWidth: 1 + p * 2.5)
                }
            }
        }
        .background(Color.black)
    }
}

// MARK: - P1 Turbo de um botão

struct TurboOneButtonView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var background: BackgroundService
    @State private var heavy: [(app: NSRunningApplication, memory: Int64)] = []
    @State private var toClose: Set<pid_t> = []
    @State private var phase = 0 // 0 = escolher, 1 = hiperespaço, 2 = pronto
    @State private var freeBefore: Int64 = 0
    @State private var memBefore: Int64 = 0
    @State private var resultText = ""

    var body: some View {
        let theme = app.theme
        ZStack {
            if phase == 1 {
                HyperspaceView(theme: theme, speed: 1.6).ignoresSafeArea()
                VStack(spacing: 12) {
                    GlitchText(text: "TURBO!", font: .mono(54, .black), color: theme.secondary, theme: theme)
                    Text("Fechando apps pesados e limpando o lixo…").font(.mono(13, .bold)).foregroundColor(.white)
                }
            } else {
                Color.black.opacity(0.8).ignoresSafeArea().onTapGesture { close() }
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Image(systemName: "speedometer").font(.system(size: 28, weight: .bold)).foregroundColor(theme.secondary)
                        Text(phase == 2 ? "TURBO CONCLUÍDO" : "TURBO DE UM BOTÃO").font(.mono(20, .black)).foregroundColor(theme.text)
                        Spacer()
                        Button { close() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 20)) }
                            .buttonStyle(.plain).foregroundColor(theme.dim)
                    }
                    if phase == 2 {
                        Text(resultText).font(.mono(13)).foregroundColor(theme.text).fixedSize(horizontal: false, vertical: true)
                        Button("FECHAR") { close() }.buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true))
                    } else {
                        Text("Um toque: limpa caches e temporários (seguro) e fecha os apps pesados que você marcar. Os apps fecham normalmente: se tiver algo sem salvar, eles perguntam antes.")
                            .font(.mono(11)).foregroundColor(theme.dim).fixedSize(horizontal: false, vertical: true)
                        Text("APPS PESADOS ABERTOS").font(.mono(10, .bold)).foregroundColor(theme.dim)
                        if heavy.isEmpty {
                            Text("Nenhum app pesado agora. 👍").font(.mono(11)).foregroundColor(theme.primary)
                        }
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(heavy, id: \.app.processIdentifier) { h in
                                    let on = toClose.contains(h.app.processIdentifier)
                                    Button {
                                        if on { toClose.remove(h.app.processIdentifier) } else { toClose.insert(h.app.processIdentifier) }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: on ? "checkmark.square.fill" : "square").foregroundColor(on ? theme.secondary : theme.dim)
                                            if let icon = h.app.icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                                            Text(h.app.localizedName ?? "App").font(.mono(12, .bold)).foregroundColor(theme.text)
                                            Spacer()
                                            Text(formatBytes(h.memory)).font(.mono(11)).foregroundColor(theme.dim)
                                        }
                                        .padding(8)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.panel))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxHeight: 220)
                        Button { go() } label: {
                            HStack { Image(systemName: "bolt.fill"); Text("TURBO AGORA") }.frame(maxWidth: .infinity)
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                    }
                }
                .padding(24)
                .frame(width: 520)
                .neonPanel(theme, color: theme.secondary)
            }
        }
        .onAppear { loadHeavy() }
    }

    private func close() { withAnimation { app.showTurbo = false } }

    private func loadHeavy() {
        let me = ProcessInfo.processInfo.processIdentifier
        let skip: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.systemuiserver"]
        var list: [(NSRunningApplication, Int64)] = []
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular && a.processIdentifier != me {
            if skip.contains((a.bundleIdentifier ?? "").lowercased()) { continue }
            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(a.processIdentifier, RUSAGE_INFO_V4, $0) }
            }
            guard ok == 0 else { continue }
            let mem = Int64(usage.ri_phys_footprint)
            if mem > 700_000_000 { list.append((a, mem)) }
        }
        heavy = list.sorted { $0.1 > $1.1 }.map { (app: $0.0, memory: $0.1) }
    }

    private func go() {
        freeBefore = app.volumes.first(where: { $0.isRoot })?.free ?? 0
        let closing = heavy.filter { toClose.contains($0.app.processIdentifier) }
        let memFreed = closing.reduce(Int64(0)) { $0 + $1.memory }
        SoundFX.shared.play(.turbo)
        MascotVoice.shared.say("Ativando o turbo!")
        withAnimation { phase = 1 }
        for h in closing { h.app.terminate() }
        background.history = history
        background.app = app
        background.quickClean(automatic: false)
        GameStore.shared.event(.turbo)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            app.refreshVolumes()
            let after = app.volumes.first(where: { $0.isRoot })?.free ?? freeBefore
            let gained = max(0, after - freeBefore)
            resultText = "⚡ \(closing.count) app\(closing.count == 1 ? "" : "s") fechado\(closing.count == 1 ? "" : "s") (\(formatBytes(memFreed)) de memória).\n🧹 Limpeza rápida em andamento\(gained > 0 ? ": já liberou \(formatBytes(gained))" : "") — o resultado aparece no Histórico."
            withAnimation { phase = 2 }
            SoundFX.shared.play(.success)
        }
    }
}

// MARK: - Modo Cockpit (tela cheia)

struct CockpitView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var monitor: MonitorStore
    @EnvironmentObject var cleaner: CleanerStore

    var body: some View {
        let theme = app.theme
        GeometryReader { geo in
            let big = min(geo.size.width / 3.4, geo.size.height / 2.4)
            ZStack {
                Color.black.ignoresSafeArea()
                HyperspaceView(theme: theme, speed: 0.15 + monitor.cpu / 100).opacity(0.35).ignoresSafeArea()
                VStack(spacing: 18) {
                    HStack {
                        Text("COCKPIT").font(.mono(22, .black)).foregroundColor(theme.primary).neonGlow(theme.primary, radius: 6)
                        Text("// TURBOCLEAN 3.0").font(.mono(12)).foregroundColor(theme.dim)
                        Spacer()
                        Text(Date(), style: .time).font(.mono(16, .bold)).foregroundColor(theme.text)
                        Button { exit() } label: { Label("SAIR (esc)", systemImage: "xmark") }
                            .buttonStyle(NeonButtonStyle(color: theme.danger))
                            .keyboardShortcut(.cancelAction)
                    }
                    HStack(spacing: 24) {
                        dial(theme, "PROCESSADOR", monitor.cpu / 100, "\(Int(monitor.cpu))%", theme.primary, size: big)
                        dial(theme, "MEMÓRIA", monitor.memoryFraction, formatBytes(monitor.memoryUsed), theme.secondary, size: big)
                        if let v = app.volumes.first(where: { $0.isRoot }) {
                            dial(theme, "DISCO", 1 - v.freeFraction, "\(formatBytes(v.free)) livres", theme.accent, size: big)
                        }
                    }
                    HStack(spacing: 16) {
                        sparkPanel(theme, "CPU", monitor.cpuHistory, theme.primary)
                        sparkPanel(theme, "RAM", monitor.memHistory, theme.secondary)
                        sparkPanel(theme, "REDE", monitor.netHistory, theme.accent)
                    }
                    .frame(height: max(80, geo.size.height * 0.16))
                    HStack(spacing: 16) {
                        ForEach(monitor.apps.prefix(5)) { a in
                            HStack(spacing: 6) {
                                if let icon = a.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                                Text(a.name).font(.mono(10, .bold)).foregroundColor(theme.text).lineLimit(1)
                                Text(formatBytes(a.memory)).font(.mono(9)).foregroundColor(theme.dim)
                            }
                            .padding(8)
                            .neonPanel(theme, glow: false)
                        }
                    }
                }
                .padding(30)
            }
        }
        .onAppear {
            monitor.start()
            if let w = NSApp.keyWindow, !w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
            SoundFX.shared.play(.boot)
        }
    }

    private func exit() {
        if let w = NSApp.keyWindow, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        withAnimation { app.showCockpit = false }
    }

    private func dial(_ theme: Theme, _ title: String, _ value: Double, _ text: String, _ color: Color, size: CGFloat) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(theme.dim.opacity(0.2), lineWidth: size * 0.07)
                Circle()
                    .trim(from: 0, to: max(0.01, min(1, value)))
                    .stroke(AngularGradient(colors: [color.opacity(0.4), color], center: .center), style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .neonGlow(color, radius: 10)
                ForEach(0..<36) { i in
                    Rectangle().fill(theme.dim.opacity(0.4)).frame(width: 2, height: size * 0.04)
                        .offset(y: -size * 0.43).rotationEffect(.degrees(Double(i) * 10))
                }
                VStack(spacing: 2) {
                    Text("\(Int(value * 100))").font(.mono(size * 0.22, .black)).foregroundColor(color)
                    Text(text).font(.mono(max(9, size * 0.05), .bold)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .frame(width: size, height: size)
            .animation(.easeOut(duration: 0.8), value: value)
            Text(title).font(.mono(12, .black)).foregroundColor(theme.dim)
        }
    }

    private func sparkPanel(_ theme: Theme, _ title: String, _ values: [Double], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.mono(10, .bold)).foregroundColor(theme.dim)
            GeometryReader { g in
                Path { p in
                    guard values.count > 1 else { return }
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: g.size.width * CGFloat(i) / CGFloat(values.count - 1), y: g.size.height * (1 - CGFloat(min(1, max(0, v)))))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                .stroke(color, lineWidth: 2)
                .neonGlow(color, radius: 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .neonPanel(theme, color: color, glow: false)
    }
}

// MARK: - N10 Modo "Mac novo"

struct MacNovoView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var startup: StartupStore
    @StateObject private var workshop = WorkshopStore()

    @State private var step = 0 // 0 início, 1 medindo, 2 analisando, 3 revisar, 4 limpando, 5 extras, 6 relatório
    @State private var before: Snapshot?
    @State private var after: Snapshot?
    @State private var emptyTrash = false
    @State private var rebuildOpenWith = true
    @State private var flushDNS = true

    struct Snapshot {
        let free: Int64
        let memory: Int64
        let startupItems: Int
        let trash: Int64
        let benchmark: Double // segundos para uma tarefa fixa
    }

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    ScreenHeader(theme: theme, title: "Modo Mac Novo", subtitle: "Faxina guiada, com antes e depois", symbol: "wand.and.stars")
                    HelpButton(theme: theme, text: "Um passo a passo para deixar o Mac com cara de novo:\n1) mede o Mac agora\n2) procura lixo (só o seguro vem marcado)\n3) você revisa e confirma\n4) ajustes extras opcionais\n5) mostra o antes e depois.\nNada pessoal é apagado sem você ver.")
                }
                WizardSteps(theme: theme, steps: ["Medir", "Analisar", "Revisar", "Limpar", "Extras", "Relatório"], current: max(0, step - 1))

                switch step {
                case 0: intro(theme)
                case 1, 2: working(theme, step == 1 ? "Medindo o Mac (espaço, memória, velocidade)…" : cleaner.progressText.isEmpty ? "Procurando lixo…" : cleaner.progressText)
                case 3: review(theme)
                case 4: working(theme, cleaner.progressText.isEmpty ? "Limpando…" : cleaner.progressText)
                case 5: extras(theme)
                default: report(theme)
                }
            }
            .padding(26)
        }
        .onChange(of: cleaner.isScanning) { scanning in
            if !scanning && step == 2 { step = 3 }
        }
        .onChange(of: cleaner.isCleaning) { cleaning in
            if !cleaning && step == 4 {
                cleaner.showCelebration = false
                step = 5
            }
        }
    }

    private func intro(_ theme: Theme) -> some View {
        HStack(spacing: 24) {
            RobotSprite(theme: theme, mood: .happy, size: 110)
            VStack(alignment: .leading, spacing: 10) {
                Text("Vamos deixar seu Mac com cara de novo?").font(.mono(18, .black)).foregroundColor(theme.text)
                Text("Leva poucos minutos. Eu meço tudo antes, limpo só o que é seguro (o resto você escolhe) e no final mostro a diferença.")
                    .font(.mono(12)).foregroundColor(theme.dim).fixedSize(horizontal: false, vertical: true)
                Button { start() } label: { Label("COMEÇAR", systemImage: "play.fill") }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                    .disabled(cleaner.isBusy)
            }
        }
        .padding(22)
        .neonPanel(theme, color: theme.secondary)
    }

    private func working(_ theme: Theme, _ text: String) -> some View {
        HStack(spacing: 18) {
            RobotSprite(theme: theme, mood: .eating, size: 80)
            VStack(alignment: .leading, spacing: 8) {
                Text(text).font(.mono(13, .bold)).foregroundColor(theme.text).lineLimit(2)
                ProgressView().progressViewStyle(.linear).tint(theme.secondary)
            }
        }
        .padding(22)
        .neonPanel(theme)
    }

    private func review(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ENCONTREI \(formatBytes(cleaner.totalSize)) PARA LIMPAR").font(.mono(16, .black)).foregroundColor(theme.primary)
            Text("Marcados: \(formatBytes(cleaner.selectedSize)) (só lixo seguro). Para escolher item por item, abra a tela Limpeza antes de confirmar.")
                .font(.mono(11)).foregroundColor(theme.dim).fixedSize(horizontal: false, vertical: true)
            ForEach(cleaner.visibleResults.prefix(8), id: \.definition.id) { r in
                HStack {
                    Image(systemName: r.definition.symbol).foregroundColor(theme.primary).frame(width: 20)
                    Text(r.definition.title).font(.mono(11)).foregroundColor(theme.text).lineLimit(1)
                    Spacer()
                    Text(formatBytes(r.totalSize)).font(.mono(11, .bold)).foregroundColor(theme.text)
                }
            }
            HStack {
                Button("Revisar na tela Limpeza") { app.section = .clean }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                Spacer()
                Button { confirmClean() } label: { Label("LIMPAR \(formatBytes(cleaner.selectedSize))", systemImage: "sparkles") }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                    .disabled(cleaner.selectedSize == 0)
                Button("Pular") { step = 5 }.buttonStyle(NeonButtonStyle(color: theme.dim))
            }
        }
        .padding(18)
        .neonPanel(theme)
    }

    private func extras(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("AJUSTES EXTRAS (OPCIONAIS)").font(.mono(13, .black)).foregroundColor(theme.secondary)
            Toggle(isOn: $emptyTrash) {
                Text("Esvaziar a Lixeira (\(formatBytes(cleaner.trashSize ?? 0))) — apaga para sempre").font(.mono(11)).foregroundColor(theme.text)
            }
            Toggle(isOn: $rebuildOpenWith) {
                Text("Arrumar o menu \"Abrir com\" (apps repetidos)").font(.mono(11)).foregroundColor(theme.text)
            }
            Toggle(isOn: $flushDNS) {
                Text("Renovar o DNS da internet (pede a senha do Mac)").font(.mono(11)).foregroundColor(theme.text)
            }
            Button { runExtras() } label: { Label("CONTINUAR", systemImage: "arrow.right") }
                .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                .disabled(workshop.running != nil)
        }
        .toggleStyle(.switch)
        .padding(18)
        .neonPanel(theme, color: theme.secondary)
        .onAppear { cleaner.refreshTrashSize() }
    }

    private func report(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("MAC NOVO!").font(.mono(28, .black)).foregroundColor(theme.secondary).neonGlow(theme.secondary, radius: 8)
                Spacer()
                Button("Fazer de novo") { step = 0 }.buttonStyle(NeonButtonStyle(color: theme.dim))
            }
            if let b = before, let a = after {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                    compare(theme, "Espaço livre", formatBytes(b.free), formatBytes(a.free), a.free >= b.free)
                    compare(theme, "Lixeira", formatBytes(b.trash), formatBytes(a.trash), a.trash <= b.trash)
                    compare(theme, "Memória em uso", formatBytes(b.memory), formatBytes(a.memory), a.memory <= b.memory)
                    compare(theme, "Apps ao ligar", "\(b.startupItems)", "\(a.startupItems)", a.startupItems <= b.startupItems)
                    compare(theme, "Teste de velocidade", String(format: "%.2f s", b.benchmark), String(format: "%.2f s", a.benchmark), a.benchmark <= b.benchmark * 1.05)
                }
                Text("Ganhou \(formatBytes(max(0, a.free - b.free))) de espaço. Dica: em Inicialização você desliga apps que abrem sozinhos.")
                    .font(.mono(11)).foregroundColor(theme.dim)
            }
        }
        .padding(18)
        .neonPanel(theme, color: theme.secondary)
    }

    private func compare(_ theme: Theme, _ title: String, _ b: String, _ a: String, _ better: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.mono(9, .bold)).foregroundColor(theme.dim)
            HStack(spacing: 8) {
                Text(b).font(.mono(12)).foregroundColor(theme.dim).strikethrough(true)
                Image(systemName: "arrow.right").foregroundColor(theme.dim)
                Text(a).font(.mono(14, .black)).foregroundColor(better ? theme.primary : theme.text)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonPanel(theme, glow: false)
    }

    // MARK: Ações

    private func start() {
        step = 1
        SoundFX.shared.play(.turbo)
        measure { snap in
            before = snap
            step = 2
            cleaner.scan(volume: app.volumes.first(where: { $0.isRoot }), protected: app.protectedFolders)
        }
    }

    private func confirmClean() {
        let alert = NSAlert()
        alert.messageText = "Limpar \(formatBytes(cleaner.selectedSize))?"
        alert.informativeText = "Só o que está marcado. Caches e temporários são apagados; itens pessoais vão para a Lixeira."
        alert.addButton(withTitle: "Limpar")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        step = 4
        cleaner.clean(volume: app.volumes.first(where: { $0.isRoot }), safeMode: app.safeMode, protected: app.protectedFolders, history: history)
    }

    private func runExtras() {
        if rebuildOpenWith { workshop.run(.openWith, monitorFreeBefore: nil) }
        let finish = {
            if flushDNS {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { workshop.run(.dns, monitorFreeBefore: nil) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                app.refreshVolumes()
                measure { snap in
                    after = snap
                    step = 6
                    SoundFX.shared.play(.success)
                    MascotVoice.shared.say("Pronto! Seu Mac está com cara de novo.")
                }
            }
        }
        if emptyTrash {
            cleaner.emptyTrash(history: history) { finish() }
        } else {
            finish()
        }
    }

    private func measure(_ done: @escaping (Snapshot) -> Void) {
        let free = VolumeInfo.load().first(where: { $0.isRoot })?.free ?? 0
        let startupCount = startup.items.filter { $0.enabled }.count
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (Int64, Int64, Double) in
                var stats = vm_statistics64()
                var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
                _ = withUnsafeMutablePointer(to: &stats) {
                    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
                }
                let page = Int64(vm_kernel_page_size)
                let mem = (Int64(stats.active_count) + Int64(stats.wire_count) + Int64(stats.compressor_page_count)) * page
                let trash = DiskScanner.allocatedSize(of: trashURL)
                // Teste fixo: escreve e lê 128 MB num arquivo temporário.
                let start = Date()
                let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("turbo-bench-\(UUID().uuidString)")
                let chunk = Data(repeating: 0xA5, count: 8 * 1_048_576)
                if FileManager.default.createFile(atPath: tmp.path, contents: nil), let h = try? FileHandle(forWritingTo: tmp) {
                    for _ in 0..<16 { h.write(chunk) }
                    try? h.synchronize()
                    try? h.close()
                    _ = try? Data(contentsOf: tmp)
                }
                try? FileManager.default.removeItem(at: tmp)
                return (mem, trash, Date().timeIntervalSince(start))
            }.value
            done(Snapshot(free: free, memory: result.0, startupItems: startupCount, trash: result.1, benchmark: result.2))
        }
    }
}

// MARK: - U4 Mini painel no raio da barra

struct MiniPanelView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var background: BackgroundService
    @EnvironmentObject var offtime: OFFTimeStore
    @ObservedObject var awake = KeepAwake.shared
    @ObservedObject var forecast = DiskForecast.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let theme = app.theme
        let root = app.volumes.first(where: { $0.isRoot })
        let score = healthScore(volume: root, junk: cleaner.scannedVolumeID == root?.id ? cleaner.totalSize : nil)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TurbineView(theme: theme, speed: background.isQuickCleaning ? 0.9 : 0.1, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text("TURBOCLEAN").font(.mono(13, .black)).foregroundColor(theme.primary)
                    Text("Saúde \(Int(score)) · \(healthLabel(score))").font(.mono(10, .bold)).foregroundColor(theme.text)
                }
                Spacer()
                ZStack {
                    Circle().stroke(theme.dim.opacity(0.3), lineWidth: 5)
                    Circle().trim(from: 0, to: score / 100).stroke(theme.secondary, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text("\(Int(score))").font(.mono(11, .black)).foregroundColor(theme.text)
                }
                .frame(width: 40, height: 40)
            }
            ForEach(app.volumes) { v in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Image(systemName: v.symbol).foregroundColor(theme.primary)
                        Text(v.name).font(.mono(10, .bold)).foregroundColor(theme.text).lineLimit(1)
                        Spacer()
                        Text("\(formatBytes(v.free)) livres").font(.mono(10)).foregroundColor(theme.dim)
                    }
                    NeonProgressBar(theme: theme, value: 1 - v.freeFraction).frame(height: 6)
                }
            }
            if let d = forecast.daysUntilFull {
                Label("Disco cheio em ~\(d) dias", systemImage: "calendar.badge.exclamationmark")
                    .font(.mono(10, .bold)).foregroundColor(d < 14 ? theme.danger : Color.yellow)
            }
            if offtime.isBusy || offtime.blackoutActive {
                HStack(spacing: 6) {
                    Image(systemName: "power.circle.fill").foregroundColor(theme.secondary)
                    Text(offtime.running || offtime.paused ? "OFFTime: \(offtime.clockText)" : "OFFTime: \(offtime.stateLabel)")
                        .font(.mono(10, .bold)).foregroundColor(theme.text)
                    Spacer()
                    if offtime.running && offtime.selectedAction.isPowerOff && !offtime.ejecting {
                        Button("+5m") { offtime.delayFiveMinutes() }
                            .buttonStyle(.borderless)
                            .font(.mono(10, .black))
                            .foregroundColor(theme.accent)
                    }
                    Button("Cancelar") { offtime.cancelAll() }
                        .buttonStyle(.borderless)
                        .font(.mono(10, .black))
                        .foregroundColor(theme.danger)
                }
            }
            if let msg = background.lastMessage {
                Text(msg).font(.mono(9)).foregroundColor(theme.dim).lineLimit(2)
            }
            Divider().background(theme.dim)
            HStack(spacing: 8) {
                miniButton(theme, background.isQuickCleaning ? "Limpando…" : "Limpeza rápida", "bolt.fill", theme.secondary) {
                    background.history = history
                    background.app = app
                    background.quickClean(automatic: false)
                }
                .disabled(background.isQuickCleaning)
                miniButton(theme, "OFFTime", "power.circle.fill", theme.primary) {
                    app.section = .offtime
                    openMain()
                }
            }
            HStack(spacing: 8) {
                miniButton(theme, awake.isOn ? "Acordado ✓" : "Mac acordado", awake.isOn ? "sun.max.fill" : "moon.zzz.fill", awake.isOn ? Color.yellow : theme.dim) {
                    awake.toggle()
                }
                .help("Impede o Mac de dormir (bom para downloads e cópias longas).")
                miniButton(theme, "Abrir app", "macwindow", theme.accent) { openMain() }
            }
            HStack {
                Button("Atualizar") { app.refreshVolumes() }.buttonStyle(.borderless).foregroundColor(theme.dim)
                Spacer()
                Button("Sair") { NSApp.terminate(nil) }.buttonStyle(.borderless).foregroundColor(theme.dim).keyboardShortcut("q")
            }
            .font(.mono(10))
        }
        .padding(16)
        .frame(width: 300)
        .background(theme.background)
        .preferredColorScheme(.dark)
        .onAppear { app.refreshVolumes() }
    }

    private func openMain() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func miniButton(_ theme: Theme, _ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                Text(title).font(.mono(9, .bold)).lineLimit(1)
            }
            .foregroundColor(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.5)))
        }
        .buttonStyle(.plain)
    }
}

/// Indicador de passos com qualquer quantidade de etapas.
struct WizardSteps: View {
    let theme: Theme
    let steps: [String]
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                let done = i < current, now = i == current
                HStack(spacing: 5) {
                    Image(systemName: done ? "checkmark.circle.fill" : "\(i + 1).circle\(now ? ".fill" : "")")
                        .foregroundColor(done || now ? theme.secondary : theme.dim)
                    Text(s.uppercased()).font(.mono(9, now ? .black : .regular)).foregroundColor(now ? theme.text : theme.dim).lineLimit(1)
                }
                .neonGlow(now ? theme.secondary : .clear, radius: 4)
                if i < steps.count - 1 {
                    Rectangle().fill(done ? theme.secondary : theme.dim.opacity(0.3)).frame(height: 2).frame(minWidth: 8, maxWidth: 40)
                }
            }
        }
    }
}
