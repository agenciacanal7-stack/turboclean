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
                    alerts.insert("⚠️ \(app.localizedName ?? "Um app") \(reason).", at: 0)
                    if alerts.count > 5 { alerts.removeLast() }
                    SoundFX.shared.play(.error)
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

// MARK: - Tela

struct MonitorView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: MonitorStore
    @State private var sortByCPU = false

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ScreenHeader(theme: theme, title: "Monitor ao Vivo", subtitle: "Processador, memória, disco e internet em tempo real", symbol: "waveform.path.ecg")
                    AIAskButton(theme: theme, title: "IA: por que está lento?") { AIPrompts.performance(store, app: app) }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    gauge(theme, "PROCESSADOR", "\(Int(store.cpu))%", store.cpuHistory, theme.primary)
                    gauge(theme, "MEMÓRIA", "\(formatBytes(store.memoryUsed)) de \(formatBytes(store.memoryTotal))", store.memHistory, theme.secondary)
                    gauge(theme, "INTERNET", "↓ \(speed(store.netIn))  ↑ \(speed(store.netOut))", store.netHistory, theme.accent)
                    if let v = app.selectedVolume {
                        gauge(theme, "DISCO \(v.name.uppercased())", "\(formatBytes(v.free)) livres", Array(repeating: 1 - v.freeFraction, count: 60), theme.danger)
                    }
                }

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
                    .padding(12)
                    .neonPanel(theme, color: theme.danger)
                }

                HStack {
                    Text("APPS ABERTOS").font(.mono(12, .bold)).foregroundColor(theme.dim)
                    Spacer()
                    Picker("", selection: $sortByCPU) {
                        Text("Por memória").tag(false)
                        Text("Por processador").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                }

                let apps = sortByCPU ? store.apps.sorted { $0.cpu > $1.cpu } : store.apps
                ForEach(apps) { usage in
                    HStack(spacing: 12) {
                        if let icon = usage.icon {
                            Image(nsImage: icon).resizable().frame(width: 26, height: 26)
                        }
                        Text(usage.name).font(.mono(12, .bold)).foregroundColor(theme.text).lineLimit(1)
                        Spacer()
                        meter(theme, value: min(1, usage.cpu / 100), label: "\(Int(usage.cpu))% CPU", color: usage.cpu > 85 ? theme.danger : theme.primary)
                        meter(theme, value: min(1, Double(usage.memory) / Double(max(1, store.memoryTotal)) * 4), label: formatBytes(usage.memory), color: usage.memory > 4 * 1_073_741_824 ? theme.danger : theme.secondary)
                        if usage.app.bundleIdentifier != Bundle.main.bundleIdentifier {
                            Button("Fechar") { store.quit(usage, force: false) }
                                .buttonStyle(NeonButtonStyle(color: theme.accent))
                            Button("Forçar") { store.quit(usage, force: true) }
                                .buttonStyle(NeonButtonStyle(color: theme.danger))
                                .help("Fecha na hora, sem salvar. Use só se o app travou.")
                        }
                    }
                    .padding(10)
                    .neonPanel(theme, color: theme.dim, glow: false)
                }
            }
            .padding(26)
        }
        .onAppear { store.start() }
        .onDisappear { store.stop() }
    }

    private func speed(_ bytesPerSecond: Double) -> String {
        formatBytes(Int64(bytesPerSecond)) + "/s"
    }

    private func meter(_ theme: Theme, value: Double, label: String, color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(label).font(.mono(10, .bold)).foregroundColor(theme.text)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.dim.opacity(0.25))
                    Capsule().fill(color).frame(width: max(3, geo.size.width * CGFloat(value)))
                        .neonGlow(color, radius: 3)
                }
            }
            .frame(height: 5)
        }
        .frame(width: 110)
    }

    private func gauge(_ theme: Theme, _ title: String, _ value: String, _ history: [Double], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.mono(10, .bold)).foregroundColor(theme.dim)
            Text(value).font(.mono(15, .black)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Sparkline(values: history, color: color)
                .frame(height: 54)
        }
        .padding(14)
        .neonPanel(theme, color: color)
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
