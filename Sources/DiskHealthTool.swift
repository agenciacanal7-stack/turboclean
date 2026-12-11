import SwiftUI
import AppKit

struct DiskHealthReport: Identifiable {
    let id: String
    let name: String
    let model: String
    let smart: String          // Verified, Failing, Not Supported…
    let solidState: Bool
    let trim: String
    let capacity: Int64
    let free: Int64
    let protocolName: String
    let isInternal: Bool
    let fileSystem: String

    var status: Status {
        let s = smart.lowercased()
        if s.contains("fail") { return .bad }
        if s.contains("verified") { return free < 10 * 1_073_741_824 ? .warning : .good }
        return .unknown
    }

    enum Status { case good, warning, bad, unknown }
}

@MainActor
final class DiskHealthStore: ObservableObject {
    @Published private(set) var reports: [DiskHealthReport] = []
    @Published private(set) var isLoading = false
    @Published private(set) var verifyOutput = ""
    @Published private(set) var isVerifying = false

    func load(volumes: [VolumeInfo]) {
        guard !isLoading else { return }
        isLoading = true
        let vols = volumes
        Task {
            let list = await Task.detached(priority: .userInitiated) { () -> [DiskHealthReport] in
                vols.compactMap { DiskHealthStore.report(for: $0) }
            }.value
            self.reports = list
            self.isLoading = false
            SoundFX.shared.play(.found)
        }
    }

    nonisolated static func report(for volume: VolumeInfo) -> DiskHealthReport? {
        guard let data = run("/usr/sbin/diskutil", ["info", "-plist", volume.url.path]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        // O SMART fica no disco físico; para volumes APFS, pergunta ao disco "pai".
        var smart = plist["SMARTStatus"] as? String ?? ""
        var model = plist["MediaName"] as? String ?? ""
        if (smart.isEmpty || smart == "Not Supported"), let parent = plist["ParentWholeDisk"] as? String,
           let pdata = run("/usr/sbin/diskutil", ["info", "-plist", parent]),
           let pplist = try? PropertyListSerialization.propertyList(from: pdata, format: nil) as? [String: Any] {
            smart = pplist["SMARTStatus"] as? String ?? smart
            if model.isEmpty { model = pplist["MediaName"] as? String ?? "" }
        }
        if let store = plist["APFSPhysicalStores"] as? [[String: Any]], (smart.isEmpty || smart == "Not Supported"),
           let dev = store.first?["APFSPhysicalStore"] as? String,
           let pdata = run("/usr/sbin/diskutil", ["info", "-plist", dev]),
           let pplist = try? PropertyListSerialization.propertyList(from: pdata, format: nil) as? [String: Any] {
            smart = pplist["SMARTStatus"] as? String ?? smart
            if model.isEmpty { model = pplist["MediaName"] as? String ?? "" }
        }
        let trimValue = plist["TRIMSupported"] as? Bool
        return DiskHealthReport(
            id: volume.id,
            name: volume.name,
            model: model.isEmpty ? "Disco" : model,
            smart: smart.isEmpty ? "Not Supported" : smart,
            solidState: plist["SolidState"] as? Bool ?? false,
            trim: trimValue == nil ? "—" : (trimValue! ? "Ligado" : "Desligado"),
            capacity: volume.total,
            free: volume.free,
            protocolName: plist["BusProtocol"] as? String ?? "—",
            isInternal: plist["Internal"] as? Bool ?? volume.isInternal,
            fileSystem: plist["FilesystemName"] as? String ?? plist["FilesystemUserVisibleName"] as? String ?? "—"
        )
    }

    nonisolated static func run(_ tool: String, _ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data
    }

    /// Verifica a estrutura do disco (só leitura, não muda nada).
    func verify(_ report: DiskHealthReport) {
        guard !isVerifying else { return }
        isVerifying = true
        verifyOutput = "> diskutil verifyVolume \(report.id)\n"
        SoundFX.shared.play(.whoosh)
        let path = report.id
        Task {
            let out = await Task.detached(priority: .userInitiated) { () -> String in
                let data = DiskHealthStore.run("/usr/sbin/diskutil", ["verifyVolume", path]) ?? Data()
                return String(data: data, encoding: .utf8) ?? ""
            }.value
            self.verifyOutput += out.isEmpty ? "O macOS não deixou verificar este disco agora (ele pode estar em uso). Tente pelo Utilitário de Disco → Primeiros Socorros." : out
            let ok = out.lowercased().contains("appears to be ok") || out.lowercased().contains("is ok")
            SoundFX.shared.play(ok ? .success : .error)
            self.isVerifying = false
        }
    }
}

struct DiskHealthView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: DiskHealthStore

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ScreenHeader(theme: theme, title: "Saúde do Disco", subtitle: "SSD e HDs: está tudo bem?", symbol: "stethoscope")
                    HelpButton(theme: theme, text: "Lê o “SMART” do disco: um autoteste que o próprio SSD/HD faz. “Verificado” = tudo certo. “Falhando” = faça backup já e troque o disco. Também mostra se o TRIM (que mantém o SSD rápido) está ligado e se o espaço livre está baixo (menos de 10 GB deixa o Mac lento). O botão “Verificar” roda o Primeiros Socorros em modo só leitura.")
                    Button { app.refreshVolumes(); store.load(volumes: app.volumes) } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(NeonButtonStyle(color: theme.primary))
                }
                if store.isLoading {
                    HStack { TurbineView(theme: theme, speed: 0.6, size: 40); Text("Examinando discos…").font(.mono(12)).foregroundColor(theme.text) }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 14)], spacing: 14) {
                    ForEach(store.reports) { r in card(theme, r) }
                }
                if !store.verifyOutput.isEmpty {
                    ScrollView {
                        Text(store.verifyOutput)
                            .font(.mono(10))
                            .foregroundColor(theme.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(12)
                    }
                    .frame(height: 200)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.6)))
                }
            }
            .padding(26)
        }
        .onAppear { if store.reports.isEmpty { store.load(volumes: app.volumes) } }
    }

    private func card(_ theme: Theme, _ r: DiskHealthReport) -> some View {
        let (color, icon, label): (Color, String, String) = {
            switch r.status {
            case .good: return (theme.primary, "checkmark.seal.fill", "SAUDÁVEL")
            case .warning: return (theme.danger, "exclamationmark.triangle.fill", "POUCO ESPAÇO")
            case .bad: return (Color.red, "xmark.octagon.fill", "FALHANDO: FAÇA BACKUP")
            case .unknown: return (theme.dim, "questionmark.circle.fill", "SEM DADOS SMART")
            }
        }()
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: r.isInternal ? "internaldrive.fill" : "externaldrive.fill")
                    .font(.system(size: 30)).foregroundColor(theme.text)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.mono(15, .black)).foregroundColor(theme.text)
                    Text(r.model).font(.mono(9)).foregroundColor(theme.dim).lineLimit(1)
                }
                Spacer()
                Image(systemName: icon).font(.system(size: 34)).foregroundColor(color).neonGlow(color, radius: 8)
            }
            Text(label).font(.mono(14, .black)).foregroundColor(color)
            HStack(spacing: 10) {
                chip(theme, r.solidState ? "bolt.fill" : "opticaldiscdrive", r.solidState ? "SSD" : "HD")
                chip(theme, "scissors", "TRIM \(r.trim)")
                chip(theme, "cable.connector", r.protocolName)
                chip(theme, "doc.badge.gearshape", r.fileSystem)
            }
            NeonProgressBar(theme: theme, value: r.capacity > 0 ? 1 - Double(r.free) / Double(r.capacity) : 0)
            HStack {
                Text("\(formatBytes(r.free)) livres de \(formatBytes(r.capacity))").font(.mono(10)).foregroundColor(theme.dim)
                Spacer()
                Button {
                    store.verify(r)
                } label: { Label(store.isVerifying ? "Verificando…" : "Verificar", systemImage: "cross.case.fill") }
                .buttonStyle(NeonButtonStyle(color: theme.accent))
                .disabled(store.isVerifying)
            }
        }
        .padding(16)
        .neonPanel(theme, color: color)
    }

    private func chip(_ theme: Theme, _ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text).font(.mono(9, .bold)).lineLimit(1)
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .foregroundColor(theme.text)
        .background(Capsule().fill(theme.primary.opacity(0.12)))
    }
}
