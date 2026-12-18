import SwiftUI
import AppKit
import Darwin

struct AppUsage: Identifiable {
    let id: pid_t
    let name: String
    let icon: NSImage?
    let memory: Int64
    let cpu: Double   // % de um núcleo
    let app: NSRunningApplication
}

@MainActor
final class MonitorStore: ObservableObject {
    @Published private(set) var cpu: Double = 0           // 0...100 (todos os núcleos)
    @Published private(set) var memoryUsed: Int64 = 0
    @Published private(set) var memoryTotal: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var netIn: Double = 0         // bytes/s
    @Published private(set) var netOut: Double = 0
    @Published private(set) var cpuHistory: [Double] = Array(repeating: 0, count: 60)
    @Published private(set) var memHistory: [Double] = Array(repeating: 0, count: 60)
    @Published private(set) var netHistory: [Double] = Array(repeating: 0, count: 60)
    @Published private(set) var apps: [AppUsage] = []
    @Published private(set) var alerts: [String] = []

    private var timer: Timer?
    private var lastCPUTicks: (used: UInt64, total: UInt64)?
    private var lastNet: (inBytes: UInt64, outBytes: UInt64, time: TimeInterval)?
    private var lastProcCPU: [pid_t: (ns: UInt64, time: TimeInterval)] = [:]
    private var heavySince: [pid_t: TimeInterval] = [:]
    private var alerted: Set<pid_t> = []
    private let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
    private lazy var timebase: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom)
    }()

    var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }

    func start() {
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func sampleOnce() {
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func push(_ value: Double, into history: inout [Double]) {
        history.append(value)
        if history.count > 60 { history.removeFirst(history.count - 60) }
    }

    private func tick() {
        sampleCPU()
        sampleMemory()
        sampleNetwork()
        sampleApps()
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let used = user + system + nice
        let total = used + idle
        if let last = lastCPUTicks, total > last.total {
            cpu = min(100, Double(used - last.used) / Double(total - last.total) * 100)
        }
        lastCPUTicks = (used, total)
        push(cpu / 100, into: &cpuHistory)
    }

    private func sampleMemory() {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Int64(vm_kernel_page_size)
        let used = (Int64(stats.active_count) + Int64(stats.wire_count) + Int64(stats.compressor_page_count)) * page
        memoryUsed = used
        push(memoryFraction, into: &memHistory)
    }

    private func sampleNetwork() {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
                let name = String(cString: ifa.ifa_name)
                if !name.hasPrefix("lo") {
                    let d = data.assumingMemoryBound(to: if_data.self).pointee
                    inBytes += UInt64(d.ifi_ibytes)
                    outBytes += UInt64(d.ifi_obytes)
                }
            }
            ptr = ifa.ifa_next
        }
        let now = Date().timeIntervalSinceReferenceDate
        if let last = lastNet, now > last.time {
            let dt = now - last.time
            netIn = inBytes >= last.inBytes ? Double(inBytes - last.inBytes) / dt : 0
            netOut = outBytes >= last.outBytes ? Double(outBytes - last.outBytes) / dt : 0
        }
        lastNet = (inBytes, outBytes, now)
        push(min(1, (netIn + netOut) / 10_000_000), into: &netHistory)
    }

    private func sampleApps() {
        let now = Date().timeIntervalSinceReferenceDate
        var list: [AppUsage] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let pid = app.processIdentifier
            var usage = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard ok == 0 else { continue }
            let cpuNs = UInt64(Double(usage.ri_user_time + usage.ri_system_time) * timebase)
            var cpuPercent = 0.0
            if let last = lastProcCPU[pid], now > last.time, cpuNs >= last.ns {
                cpuPercent = Double(cpuNs - last.ns) / ((now - last.time) * 1_000_000_000) * 100
            }
            lastProcCPU[pid] = (cpuNs, now)
            list.append(AppUsage(
                id: pid, name: app.localizedName ?? "App", icon: app.icon,
                memory: Int64(usage.ri_phys_footprint), cpu: cpuPercent, app: app
            ))

            // Alerta: app usando muito processador por 10 s, ou mais de 4 GB de memória.
            let heavy = cpuPercent > 85 || usage.ri_phys_footprint > 4 * 1_073_741_824
            if heavy {
                if heavySince[pid] == nil { heavySince[pid] = now }
                if let since = heavySince[pid], now - since > 10, !alerted.contains(pid) {
                    alerted.insert(pid)
                    let reason = cpuPercent > 85 ? "está usando \(Int(cpuPercent))% do processador" : "está usando \(formatBytes(Int64(usage.ri_phys_footprint))) de memória"
                    let appName = app.localizedName ?? "Um app"
                    alerts.insert("⚠️ \(appName) \(reason).", at: 0)
                    if alerts.count > 5 { alerts.removeLast() }
                    SoundFX.shared.play(.error)
                    SystemNotifier.shared.post(
                        id: "monitor-heavy-\(pid)",
                        title: "TurboClean: \(appName) pesado ⚠️",
                        body: "\(appName) \(reason). Clique para abrir o Desempenho.",
                        section: .monitor
                    )
                }
            } else {
                heavySince[pid] = nil
            }
        }
        apps = list.sorted { ($0.memory, $0.cpu) > ($1.memory, $1.cpu) }
    }

    func quit(_ usage: AppUsage, force: Bool) {
        SoundFX.shared.play(.zap)
        if force { usage.app.forceTerminate() } else { usage.app.terminate() }
        alerted.remove(usage.id)
    }

    func clearAlerts() { alerts.removeAll() }
}

// MARK: - Painel de Desempenho em Grade (F4)

struct MonitorView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: MonitorStore
    @EnvironmentObject var advisor: PerformanceAdvisor
    @State private var sortByCPU = false

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    ScreenHeader(
                        theme: theme,
                        title: "Desempenho",
                        subtitle: "O que está pesando no seu Mac agora",
                        symbol: "gauge.with.dots.needle.67percent"
                    )
                    Spacer()
                    AIAskButton(theme: theme, title: "IA: por que está lento?") { AIPrompts.performance(store, app: app) }
                    Button {
                        SoundFX.shared.play(.click)
                        withAnimation { app.showTurbo = true }
                    } label: {
                        Label("Alívio Turbo", systemImage: "bolt.fill")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                }

                // 4 caixinhas de status em grade
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    metricBox(theme, title: "PROCESSADOR", value: "\(Int(store.cpu))%", subtitle: store.cpu > 75 ? "Pesado agora" : "Tranquilo", symbol: "cpu", history: store.cpuHistory, color: store.cpu > 75 ? theme.danger : theme.primary)
                    metricBox(theme, title: "MEMÓRIA RAM", value: "\(Int((store.memoryFraction * 100).rounded()))%", subtitle: "\(formatBytes(store.memoryUsed)) de \(formatBytes(store.memoryTotal))", symbol: "memorychip", history: store.memHistory, color: store.memoryFraction > 0.8 ? theme.danger : theme.secondary)
                    metricBox(theme, title: "INTERNET", value: "↓ \(speed(store.netIn))", subtitle: "↑ \(speed(store.netOut))", symbol: "network", history: store.netHistory, color: theme.accent)
                    if let v = app.selectedVolume {
                        metricBox(theme, title: "DISCO LIVRE", value: formatBytes(v.free), subtitle: "de \(formatBytes(v.total))", symbol: "internaldrive.fill", history: Array(repeating: 1 - v.freeFraction, count: 30), color: v.freeFraction < 0.15 ? theme.danger : theme.primary)
                    }
                }

                // Sugestões automáticas de performance (observador IA)
                AISuggestionsStrip()

                if !store.alerts.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("ALERTAS").font(.mono(11, .black)).foregroundColor(theme.danger)
                            Spacer()
                            Button("Limpar") { store.clearAlerts() }.buttonStyle(.borderless).foregroundColor(theme.dim)
                        }
                        ForEach(store.alerts, id: \.self) { alert in
                            Text(alert).font(.mono(11)).foregroundColor(theme.text)
                        }
                    }
                    .padding(14)
                    .vintagePanel(theme, color: theme.danger, lit: true)
                }

                // Cabeçalho dos apps em grade
                HStack(spacing: 10) {
                    PanelLED(color: theme.secondary, on: true)
                    Text("APPS ABERTOS AGORA").font(.mono(11, .black)).foregroundColor(theme.dim)
                    Rectangle().fill(theme.dim.opacity(0.25)).frame(height: 1)
                    Picker("", selection: $sortByCPU) {
                        Text("Mais memória").tag(false)
                        Text("Mais CPU").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }

                let apps = sortByCPU ? store.apps.sorted { $0.cpu > $1.cpu } : store.apps
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14)], spacing: 14) {
                    ForEach(apps) { usage in
                        appCard(theme, usage)
                    }
                }
            }
            .padding(26)
        }
        .onAppear {
            store.start()
            advisor.observe(forceAI: false)
        }
        .onDisappear { store.stop() }
    }

    private func appCard(_ theme: Theme, _ usage: AppUsage) -> some View {
        let heavy = usage.memory > 2_000_000_000 || usage.cpu > 60
        let cardColor = heavy ? theme.danger : theme.primary
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let icon = usage.icon {
                    Image(nsImage: icon).resizable().frame(width: 38, height: 38)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(usage.name)
                        .font(.mono(13, .black)).foregroundColor(theme.text).lineLimit(1)
                    if heavy {
                        Pill("PESADO", color: theme.danger)
                    } else {
                        Text("Normal").font(.mono(10)).foregroundColor(theme.dim)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 14) {
                meter(theme, value: min(1, Double(usage.memory) / Double(max(1, store.memoryTotal)) * 4), label: "RAM · \(formatBytes(usage.memory))", color: usage.memory > 3 * 1_073_741_824 ? theme.danger : theme.secondary)
                meter(theme, value: min(1, usage.cpu / 100), label: "CPU · \(Int(usage.cpu))%", color: usage.cpu > 75 ? theme.danger : theme.primary)
            }

            if usage.app.bundleIdentifier != Bundle.main.bundleIdentifier {
                HStack(spacing: 8) {
                    Button("Fechar") { store.quit(usage, force: false) }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                    Button("Forçar") { store.quit(usage, force: true) }
                        .buttonStyle(NeonButtonStyle(color: theme.danger))
                        .help("Fecha na hora sem salvar (use só se travou).")
                    Spacer()
                }
            }
        }
        .padding(14)
        .vintagePanel(theme, color: cardColor, lit: heavy)
    }

    private func speed(_ bytesPerSecond: Double) -> String {
        formatBytes(Int64(bytesPerSecond)) + "/s"
    }

    private func meter(_ theme: Theme, value: Double, label: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.mono(10, .bold)).foregroundColor(theme.text).lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.dim.opacity(0.25))
                    Capsule().fill(color).frame(width: max(4, geo.size.width * CGFloat(value)))
                        .neonGlow(color, radius: 3)
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
    }

    private func metricBox(_ theme: Theme, title: String, value: String, subtitle: String, symbol: String, history: [Double], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundColor(color)
                Text(title).font(.mono(10, .black)).foregroundColor(theme.dim)
                Spacer()
                PanelLED(color: color, on: true)
            }
            Text(value).font(.mono(20, .black)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.7)
            Text(subtitle).font(.mono(10)).foregroundColor(theme.dim).lineLimit(1)
            Sparkline(values: history, color: color)
                .frame(height: 36)
        }
        .padding(14)
        .vintagePanel(theme, color: color)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(values.count - 1)
            var line = Path()
            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: CGFloat(i) * step, y: size.height * (1 - CGFloat(min(1, max(0, v)))))
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                area.addLine(to: p)
            }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.45), color.opacity(0)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(color), lineWidth: 2)
        }
        .neonGlow(color, radius: 4)
    }
}
