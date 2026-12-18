import SwiftUI
import AppKit

// MARK: - Oficina: manutenção do macOS com um clique

enum WorkshopTask: String, CaseIterable, Identifiable {
    case snapshots, ram, dns, openWith, spotlight, fonts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .snapshots: return "Snapshots do Time Machine"
        case .ram: return "Liberar RAM"
        case .dns: return "Limpar DNS"
        case .openWith: return "Consertar “Abrir com”"
        case .spotlight: return "Reindexar o Spotlight"
        case .fonts: return "Cache de fontes"
        }
    }

    var symbol: String {
        switch self {
        case .snapshots: return "clock.arrow.2.circlepath"
        case .ram: return "memorychip.fill"
        case .dns: return "network"
        case .openWith: return "contextualmenu.and.cursorarrow"
        case .spotlight: return "magnifyingglass.circle.fill"
        case .fonts: return "textformat"
        }
    }

    var help: String {
        switch self {
        case .snapshots: return "O macOS guarda cópias locais do Time Machine que ocupam espaço “escondido” (aparece como espaço removível). Isso apaga essas cópias locais. Os backups no seu HD do Time Machine NÃO são tocados. Pede a senha do Mac."
        case .ram: return "Esvazia a memória que ficou presa em caches. Útil quando o Mac está lento depois de muito tempo ligado. Pede a senha do Mac."
        case .dns: return "Limpa a memória de endereços da internet. Resolve sites que não abrem ou abrem errado. Pede a senha do Mac."
        case .openWith: return "Remove apps repetidos ou que já foram apagados do menu “Abrir com” do Finder. Não precisa de senha."
        case .spotlight: return "Faz o Spotlight reconstruir o índice do disco. Resolve buscas que não acham nada. O Mac pode ficar um pouco ocupado por alguns minutos. Pede a senha."
        case .fonts: return "Limpa o cache de fontes do macOS. Resolve letras estranhas ou apps que travam ao mostrar texto. Reinicie o Mac depois. Pede a senha."
        }
    }

    var needsAdmin: Bool { self != .openWith }

    /// Comando de shell (fixo, sem nada vindo do usuário).
    var command: String {
        switch self {
        case .snapshots: return "/usr/bin/tmutil thinlocalsnapshots / 999999999999 4; /usr/bin/tmutil listlocalsnapshots / | /usr/bin/wc -l"
        case .ram: return "/usr/sbin/purge"
        case .dns: return "/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder"
        case .openWith: return "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -kill -r -domain local -domain system -domain user"
        case .spotlight: return "/usr/bin/mdutil -E /"
        case .fonts: return "/usr/bin/atsutil databases -remove"
        }
    }
}

@MainActor
final class WorkshopStore: ObservableObject {
    @Published var running: WorkshopTask?
    @Published var results: [WorkshopTask: String] = [:]
    @Published var done: Set<WorkshopTask> = []

    func run(_ task: WorkshopTask, monitorFreeBefore: Int64?) {
        Task { _ = await runAsync(task) }
    }

    @discardableResult
    func runAsync(_ task: WorkshopTask) async -> Bool {
        guard running == nil else { return false }
        running = task
        SoundFX.shared.play(.turbo)
        let cmd = task.command
        let admin = task.needsAdmin
        let before = Self.freeSpace()

        let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
            if admin {
                let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges"]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    return p.terminationStatus == 0
                } catch {
                    return false
                }
            } else {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/sh")
                p.arguments = ["-c", cmd]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                do {
                    try p.run()
                    p.waitUntilExit()
                    return p.terminationStatus == 0
                } catch {
                    return false
                }
            }
        }.value

        let after = Self.freeSpace()
        self.running = nil
        if ok {
            self.done.insert(task)
            SoundFX.shared.play(.success)
            switch task {
            case .snapshots:
                let gained = max(0, (after ?? 0) - (before ?? 0))
                self.results[task] = gained > 50_000_000 ? "Pronto! +\(formatBytes(gained)) livres." : "Pronto! Cópias locais removidas."
            case .ram: self.results[task] = "Memória liberada."
            case .dns: self.results[task] = "DNS limpo."
            case .openWith: self.results[task] = "Menu “Abrir com” reconstruído. Pode levar 1 minuto."
            case .spotlight: self.results[task] = "Reindexando em segundo plano."
            case .fonts: self.results[task] = "Cache limpo. Reinicie o Mac."
            }
            MascotVoice.shared.say("Oficina: \(task.title) concluído.")
        } else {
            SoundFX.shared.play(.error)
            self.results[task] = "Cancelado ou sem permissão."
        }
        return ok
    }

    nonisolated static func freeSpace() -> Int64? {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else { return nil }
        return v.volumeAvailableCapacityForImportantUsage
    }
}

struct WorkshopView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var store = WorkshopStore()

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    ScreenHeader(theme: theme, title: "Oficina", subtitle: "Manutenção do macOS com um clique", symbol: "wrench.and.screwdriver.fill")
                    HelpButton(theme: theme, text: "Ferramentas de manutenção que o próprio macOS tem, mas escondidas no Terminal. Nenhuma apaga arquivos seus. As que têm cadeado pedem a senha do Mac. Passe o mouse ou clique no ? de cada uma para saber o que faz.")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)], spacing: 16) {
                    ForEach(WorkshopTask.allCases) { task in
                        WorkshopCard(theme: theme, task: task, running: store.running == task, busy: store.running != nil,
                                     done: store.done.contains(task), result: store.results[task]) {
                            store.run(task, monitorFreeBefore: nil)
                        }
                    }
                }
            }
            .padding(26)
        }
    }
}

struct WorkshopCard: View {
    let theme: Theme
    let task: WorkshopTask
    let running: Bool
    let busy: Bool
    let done: Bool
    let result: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                ZStack {
                    Circle().fill(theme.primary.opacity(0.12))
                    if running {
                        TurbineView(theme: theme, speed: 1, size: 40)
                    } else {
                        Image(systemName: done ? "checkmark.seal.fill" : task.symbol)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundColor(done ? theme.secondary : theme.primary)
                            .neonGlow(done ? theme.secondary : theme.primary, radius: 6)
                    }
                }
                .frame(width: 56, height: 56)
                Spacer()
                if task.needsAdmin {
                    Image(systemName: "lock.fill").font(.system(size: 11)).foregroundColor(theme.dim).help("Pede a senha do Mac")
                }
                HelpButton(theme: theme, text: task.help)
            }
            Text(task.title).font(.mono(13, .black)).foregroundColor(theme.text)
            Text(result ?? " ").font(.mono(10)).foregroundColor(done ? theme.primary : theme.dim).lineLimit(2)
            Button(action: action) {
                Label(running ? "Rodando…" : "Rodar", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: hovering))
            .disabled(busy)
        }
        .padding(16)
        .neonPanel(theme, color: done ? theme.secondary : nil, glow: hovering || running)
        .onHover { hovering = $0 }
    }
}
