import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Modelo

struct StartupItem: Identifiable, Hashable {
    enum Kind: String { case loginItem, userAgent, systemAgent, systemDaemon }

    let id: String
    let name: String
    let detail: String
    let kind: Kind
    let path: String?          // plist (agentes) ou nil (itens de início)
    var enabled: Bool

    var kindLabel: String {
        switch kind {
        case .loginItem: return "Abre ao entrar"
        case .userAgent: return "Segundo plano (seu usuário)"
        case .systemAgent: return "Segundo plano (todos os usuários)"
        case .systemDaemon: return "Serviço do sistema"
        }
    }

    var needsAdmin: Bool { kind == .systemAgent || kind == .systemDaemon }
}

@MainActor
final class StartupStore: ObservableObject {
    @Published private(set) var items: [StartupItem] = []
    @Published private(set) var isLoading = false
    @Published var message: String?
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    private let fm = FileManager.default
    private var home: URL { fm.homeDirectoryForCurrentUser }
    private var userDisabledDir: URL {
        home.appendingPathComponent("Library/Application Support/TurboClean/Inicializacao-Desativados", isDirectory: true)
    }
    private let systemDisabledDir = "/Library/Application Support/TurboClean-Desativados"

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Não deu para mudar a abertura automática do TurboClean: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func load() {
        guard !isLoading else { return }
        isLoading = true
        let homePath = home.path
        let userDisabledPath = userDisabledDir.path
        let sysDisabledPath = systemDisabledDir
        Task {
            let loaded = await Task.detached(priority: .userInitiated) { () -> [StartupItem] in
                var result: [StartupItem] = []
                result += Self.fetchLoginItems()
                result += Self.scanAgents(in: (homePath as NSString).appendingPathComponent("Library/LaunchAgents"), kind: .userAgent, enabled: true)
                result += Self.scanAgents(in: userDisabledPath, kind: .userAgent, enabled: false)
                result += Self.scanAgents(in: "/Library/LaunchAgents", kind: .systemAgent, enabled: true)
                result += Self.scanAgents(in: "/Library/LaunchDaemons", kind: .systemDaemon, enabled: true)
                result += Self.scanAgents(in: sysDisabledPath + "/LaunchAgents", kind: .systemAgent, enabled: false)
                result += Self.scanAgents(in: sysDisabledPath + "/LaunchDaemons", kind: .systemDaemon, enabled: false)
                return result.sorted { a, b in
                    if a.enabled != b.enabled { return a.enabled }
                    return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                }
            }.value
            self.items = loaded
            self.isLoading = false
        }
    }

    // MARK: Itens de início (apps que abrem ao entrar)

    nonisolated private static func fetchLoginItems() -> [StartupItem] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"System Events\" to get the name of every login item"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { return [] }
            let raw = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !raw.isEmpty else { return [] }
            let names = raw.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return names.map {
                StartupItem(id: "login:" + $0, name: $0, detail: "Abre sozinho quando você liga o Mac", kind: .loginItem, path: nil, enabled: true)
            }
        } catch {
            return []
        }
    }

    // MARK: Agentes em segundo plano

    nonisolated private static func scanAgents(in dir: String, kind: StartupItem.Kind, enabled: Bool) -> [StartupItem] {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        return files.filter { $0.hasSuffix(".plist") && !$0.lowercased().hasPrefix("com.apple.") }.map { file in
            let path = (dir as NSString).appendingPathComponent(file)
            let plist = NSDictionary(contentsOfFile: path)
            let label = plist?["Label"] as? String ?? (file as NSString).deletingPathExtension
            let program = (plist?["Program"] as? String) ?? ((plist?["ProgramArguments"] as? [String])?.first) ?? ""
            return StartupItem(
                id: path, name: Self.prettyName(label: label, program: program),
                detail: label, kind: kind, path: path, enabled: enabled
            )
        }
    }

    /// "com.google.keystone.agent" + "/Library/Google/.../GoogleSoftwareUpdateAgent.app/..." → "Google Software Update Agent"
    nonisolated static func prettyName(label: String, program: String) -> String {
        if let range = program.range(of: ".app/") {
            let appPath = String(program[..<range.lowerBound])
            return (appPath as NSString).lastPathComponent
        }
        let parts = label.split(separator: ".")
        if parts.count >= 2 {
            return parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
        return label
    }

    // MARK: Ligar / desligar

    func toggle(_ item: StartupItem) {
        let homeURL = home
        let disabledDir = userDisabledDir
        let sysDisabled = systemDisabledDir
        Task {
            let msg = await Task.detached(priority: .userInitiated) { () -> String in
                switch item.kind {
                case .loginItem:
                    let escaped = item.name.replacingOccurrences(of: "\"", with: "\\\"")
                    let status = Self.runTool("/usr/bin/osascript", ["-e", "tell application \"System Events\" to delete login item \"\(escaped)\""])
                    return status == 0
                        ? "“\(item.name)” não abre mais sozinho. Para voltar, use Ajustes do Sistema → Geral → Itens de Início."
                        : "Não consegui mudar “\(item.name)”. Permita o TurboClean em Privacidade e Segurança → Automação."
                case .userAgent:
                    return Self.toggleUserAgentSync(item, home: homeURL, userDisabledDir: disabledDir)
                case .systemAgent, .systemDaemon:
                    return Self.toggleSystemAgentSync(item, systemDisabledDir: sysDisabled)
                }
            }.value
            self.message = msg
            SoundFX.shared.play(item.enabled ? .zap : .found)
            self.load()
        }
    }

    nonisolated private static func toggleUserAgentSync(_ item: StartupItem, home: URL, userDisabledDir: URL) -> String {
        guard let path = item.path else { return "" }
        let fm = FileManager.default
        let uid = getuid()
        let file = (path as NSString).lastPathComponent
        let enabledPath = home.appendingPathComponent("Library/LaunchAgents/\(file)").path
        let disabledPath = userDisabledDir.appendingPathComponent(file).path
        do {
            try fm.createDirectory(at: userDisabledDir, withIntermediateDirectories: true)
            if item.enabled {
                runTool("/bin/launchctl", ["bootout", "gui/\(uid)", path])
                try fm.moveItem(atPath: path, toPath: disabledPath)
                return "“\(item.name)” desligado. Ele não roda mais em segundo plano."
            } else {
                try fm.moveItem(atPath: path, toPath: enabledPath)
                runTool("/bin/launchctl", ["bootstrap", "gui/\(uid)", enabledPath])
                return "“\(item.name)” ligado de novo."
            }
        } catch {
            return "Não consegui mudar “\(item.name)”: \(error.localizedDescription)"
        }
    }

    /// Itens de todos os usuários pedem a senha de administrador do Mac.
    nonisolated private static func toggleSystemAgentSync(_ item: StartupItem, systemDisabledDir: String) -> String {
        guard let path = item.path else { return "" }
        let sub = item.kind == .systemDaemon ? "LaunchDaemons" : "LaunchAgents"
        let file = (path as NSString).lastPathComponent
        let original = "/Library/\(sub)/\(file)"
        let parked = "\(systemDisabledDir)/\(sub)/\(file)"
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let shell: String
        if item.enabled {
            let unload = item.kind == .systemDaemon ? "launchctl bootout system \(q(original)) 2>/dev/null; " : ""
            shell = "\(unload)mkdir -p \(q(systemDisabledDir + "/" + sub)) && mv \(q(original)) \(q(parked))"
        } else {
            let load = item.kind == .systemDaemon ? "; launchctl bootstrap system \(q(original)) 2>/dev/null" : ""
            shell = "mv \(q(parked)) \(q(original))\(load)"
        }
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let status = runTool("/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with administrator privileges"])
        if status == 0 {
            return item.enabled
                ? "“\(item.name)” desligado. Vale reiniciar o Mac para sentir a diferença."
                : "“\(item.name)” ligado de novo."
        } else {
            return "Ficou como estava (senha cancelada ou sem permissão)."
        }
    }

    @discardableResult
    nonisolated private static func runTool(_ tool: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus } catch { return -1 }
    }

    func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Tela

struct StartupView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: StartupStore

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ScreenHeader(theme: theme, title: "Inicialização", subtitle: "O que liga junto com o Mac e fica rodando escondido", symbol: "power")
                    if !store.items.isEmpty {
                        AIAskButton(theme: theme, title: "IA: o que posso desligar?") { AIPrompts.startup(store) }
                    }
                }

                HStack(spacing: 14) {
                    statBox(theme, "\(store.items.filter { $0.enabled }.count)", "LIGADOS")
                    statBox(theme, "\(store.items.filter { !$0.enabled }.count)", "DESLIGADOS PELO TURBOCLEAN")
                    Spacer()
                    Button {
                        store.load()
                    } label: {
                        Label("Atualizar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                    Button("Itens de Início do macOS") { store.openLoginItemsSettings() }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                }

                Text("Desligar não apaga nada: o programa continua instalado, só não abre sozinho. Você pode ligar de novo aqui mesmo. Itens marcados com 🔒 pedem a senha do Mac.")
                    .font(.mono(10))
                    .foregroundColor(theme.dim)
                    .fixedSize(horizontal: false, vertical: true)

                if let msg = store.message {
                    HStack {
                        Image(systemName: "info.circle.fill").foregroundColor(theme.primary)
                        Text(msg).font(.mono(11)).foregroundColor(theme.text).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button { store.message = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).foregroundColor(theme.dim)
                    }
                    .padding(12)
                    .neonPanel(theme)
                }

                if store.isLoading && store.items.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("Lendo…").font(.mono(11)).foregroundColor(theme.dim) }
                } else if store.items.isEmpty {
                    Text("Nada abrindo sozinho além do próprio macOS. 👾").font(.mono(12)).foregroundColor(theme.text)
                }

                ForEach(store.items) { item in
                    HStack(spacing: 14) {
                        Image(systemName: item.kind == .loginItem ? "app.badge.checkmark" : "gearshape.2")
                            .font(.system(size: 18))
                            .foregroundColor(item.enabled ? theme.primary : theme.dim)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.name)
                                    .font(.mono(12, .bold))
                                    .foregroundColor(item.enabled ? theme.text : theme.dim)
                                if item.needsAdmin { Text("🔒").font(.system(size: 10)) }
                                Pill(item.kindLabel, color: item.kind == .loginItem ? theme.secondary : theme.accent)
                            }
                            Text(item.detail)
                                .font(.mono(9))
                                .foregroundColor(theme.dim)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        if item.kind == .loginItem {
                            Button("Não abrir mais") { store.toggle(item) }
                                .buttonStyle(NeonButtonStyle(color: theme.danger))
                        } else {
                            Toggle("", isOn: Binding(get: { item.enabled }, set: { _ in store.toggle(item) }))
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }
                    .padding(12)
                    .neonPanel(theme, color: item.enabled ? theme.primary : theme.dim, glow: false)
                }
            }
            .padding(26)
        }
        .onAppear { if store.items.isEmpty { store.load() } }
    }

    private func statBox(_ theme: Theme, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.mono(26, .black)).foregroundColor(theme.primary).neonGlow(theme.primary, radius: 5)
            Text(label).font(.mono(9, .bold)).foregroundColor(theme.dim)
        }
        .padding(14)
        .neonPanel(theme, glow: false)
    }
}
