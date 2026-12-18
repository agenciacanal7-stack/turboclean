import SwiftUI
import AppKit

struct InstalledApp: Identifiable, Hashable {
    let id: String
    let url: URL
    let name: String
    let bundleID: String
    let size: Int64
    let lastUsed: Date?
}

struct Leftover: Identifiable, Hashable {
    let id: String
    let url: URL
    let place: String
    let size: Int64
}

@MainActor
final class UninstallerStore: ObservableObject {
    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var isLoading = false
    @Published var search = ""
    @Published var selectedApp: InstalledApp?
    @Published private(set) var leftovers: [Leftover] = []
    @Published var selectedLeftovers: Set<String> = []
    @Published private(set) var isScanningLeftovers = false
    @Published var message: String?

    var filtered: [InstalledApp] {
        guard !search.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    func load() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            let list = await Task.detached(priority: .userInitiated) { () -> [InstalledApp] in
                let fm = FileManager.default
                let dirs = [URL(fileURLWithPath: "/Applications"), fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
                var result: [InstalledApp] = []
                for dir in dirs {
                    let entries = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                    for url in entries where url.pathExtension.lowercased() == "app" {
                        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
                        let lower = id.lowercased()
                        if lower.hasPrefix("com.apple.") || lower == CategoryCatalog.appBundleID { continue }
                        result.append(InstalledApp(
                            id: url.path, url: url, name: url.deletingPathExtension().lastPathComponent,
                            bundleID: id, size: DiskScanner.allocatedSize(of: url),
                            lastUsed: DiskScanner.lastUsedDate(of: url)
                        ))
                    }
                }
                return result.sorted { $0.size > $1.size }
            }.value
            self.apps = list
            self.isLoading = false
        }
    }

    func select(_ app: InstalledApp) {
        selectedApp = app
        leftovers = []
        selectedLeftovers = []
        isScanningLeftovers = true
        message = nil
        Task {
            let found = await Task.detached(priority: .userInitiated) { UninstallerStore.findLeftovers(for: app) }.value
            guard self.selectedApp?.id == app.id else { return }
            self.leftovers = found
            self.selectedLeftovers = Set(found.map { $0.id })
            self.isScanningLeftovers = false
        }
    }

    /// Procura restos do app nas pastas da Biblioteca, pelo identificador (com.empresa.app) ou pelo nome exato.
    nonisolated static func findLeftovers(for app: InstalledApp) -> [Leftover] {
        let fm = FileManager.default
        let lib = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        let places: [(String, String)] = [
            ("Application Support", "Dados do app"),
            ("Caches", "Cache"),
            ("Preferences", "Preferências"),
            ("Containers", "Dados do app (App Store)"),
            ("Group Containers", "Dados compartilhados"),
            ("Saved Application State", "Estado das janelas"),
            ("Logs", "Registros"),
            ("HTTPStorages", "Dados de internet"),
            ("WebKit", "Dados de internet"),
            ("Cookies", "Cookies"),
            ("LaunchAgents", "Abre em segundo plano"),
            ("Application Scripts", "Scripts"),
        ]
        let id = app.bundleID.lowercased()
        let name = app.name.lowercased()
        let parts = id.split(separator: ".")
        // Identificador "curto" (ex.: com.spotify.client → spotify) só se for bem específico.
        var result: [Leftover] = []
        for (folder, label) in places {
            let dir = lib.appendingPathComponent(folder, isDirectory: true)
            guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: []) else { continue }
            for entry in entries {
                let n = entry.lastPathComponent.lowercased()
                let base = (n as NSString).deletingPathExtension
                var match = false
                if n == id || base == id || n.hasPrefix(id + ".") || n.hasSuffix("." + id) || base.hasSuffix("." + id) {
                    match = true
                } else if name.count >= 4 && (n == name || base == name) {
                    match = true
                } else if parts.count >= 3, folder == "Group Containers", n.hasSuffix("." + parts.dropFirst().joined(separator: ".")) {
                    match = true
                }
                guard match else { continue }
                if n.hasPrefix("com.apple.") { continue }
                let size = DiskScanner.allocatedSize(of: entry)
                result.append(Leftover(id: entry.path, url: entry, place: label, size: size))
            }
        }
        return result.sorted { $0.size > $1.size }
    }

    var totalToRemove: Int64 {
        (selectedApp?.size ?? 0) + leftovers.filter { selectedLeftovers.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    /// Fecha o app, aguarda encerrar e manda o app e os restos marcados para a Lixeira em segundo plano.
    func uninstall(history: HistoryStore) {
        guard let app = selectedApp, !isScanningLeftovers else { return }
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
        for running in runningApps {
            running.terminate()
        }
        let targetLeftovers = leftovers.filter { selectedLeftovers.contains($0.id) }
        let hadRunning = !runningApps.isEmpty
        isScanningLeftovers = true

        Task {
            if hadRunning {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
            let outcome = await Task.detached(priority: .userInitiated) { () -> (removed: Int64, failures: Int) in
                let fm = FileManager.default
                var removed: Int64 = 0
                var failures = 0
                // O app em si: se o macOS não deixar (apps da App Store são do sistema), o Finder pede a senha.
                do {
                    try fm.trashItem(at: app.url, resultingItemURL: nil)
                    removed += app.size
                } catch {
                    let path = app.url.path.replacingOccurrences(of: "\"", with: "\\\"")
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                    p.arguments = ["-e", "tell application \"Finder\" to delete (POSIX file \"\(path)\" as alias)"]
                    p.standardOutput = FileHandle.nullDevice
                    p.standardError = FileHandle.nullDevice
                    do {
                        try p.run()
                        p.waitUntilExit()
                        if p.terminationStatus == 0 { removed += app.size } else { failures += 1 }
                    } catch {
                        failures += 1
                    }
                }
                let lib = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library").path + "/"
                let libDepth = lib.split(separator: "/").count
                for item in targetLeftovers {
                    // Segurança: só dentro da Biblioteca do usuário, nunca a pasta-mãe.
                    guard item.url.path.hasPrefix(lib), item.url.pathComponents.count > libDepth + 2 else { failures += 1; continue }
                    do {
                        try fm.trashItem(at: item.url, resultingItemURL: nil)
                        removed += item.size
                    } catch {
                        failures += 1
                    }
                }
                return (removed, failures)
            }.value

            SoundFX.shared.play(outcome.failures == 0 ? .success : .zap)
            history.add(HistoryEntry(date: Date(), kind: .duplicates, title: "Desinstalou \(app.name)", detail: "App e \(targetLeftovers.count) restos para a Lixeira", bytes: outcome.removed))
            self.message = outcome.failures == 0
                ? "\(app.name) foi desinstalado: \(formatBytes(outcome.removed)) foram para a Lixeira."
                : "\(app.name): \(formatBytes(outcome.removed)) foram para a Lixeira, mas \(outcome.failures) itens não puderam ser removidos."
            self.isScanningLeftovers = false
            self.selectedApp = nil
            self.leftovers = []
            self.selectedLeftovers = []
            self.load()
        }
    }
}

// MARK: - Tela

struct UninstallerView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: UninstallerStore
    @EnvironmentObject var history: HistoryStore
    @State private var confirm = false

    var body: some View {
        let theme = app.theme
        HStack(spacing: 0) {
            // Lista de apps
            VStack(alignment: .leading, spacing: 12) {
                ScreenHeader(theme: theme, title: "Desinstalador", subtitle: "Remove o app e os restos espalhados", symbol: "xmark.app")
                if !store.apps.isEmpty {
                    AIAskButton(theme: theme, title: "IA: quais apps posso tirar?") { AIPrompts.apps(store) }
                }
                TextField("Procurar app…", text: $store.search)
                    .textFieldStyle(.roundedBorder)
                    .font(.mono(12))
                if store.isLoading && store.apps.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text("Lendo apps…").font(.mono(11)).foregroundColor(theme.dim) }
                }
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(store.filtered) { item in
                            let selected = store.selectedApp?.id == item.id
                            Button {
                                SoundFX.shared.play(.click)
                                store.select(item)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                        .resizable().frame(width: 28, height: 28)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name).font(.mono(12, .bold)).lineLimit(1)
                                        Text(lastUsedText(item.lastUsed)).font(.mono(9)).opacity(0.7)
                                    }
                                    Spacer()
                                    Text(formatBytes(item.size)).font(.mono(11))
                                }
                                .padding(8)
                                .foregroundColor(selected ? theme.background : theme.text)
                                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? theme.primary : theme.panel.opacity(0.6)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(22)
            .frame(width: 380)

            Rectangle().fill(theme.primary.opacity(0.3)).frame(width: 1)

            // Detalhes
            VStack(alignment: .leading, spacing: 14) {
                if let msg = store.message {
                    HStack {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(theme.primary)
                        Text(msg).font(.mono(11)).foregroundColor(theme.text).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .neonPanel(theme)
                }
                if let selected = store.selectedApp {
                    HStack(spacing: 14) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: selected.url.path))
                            .resizable().frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(selected.name).font(.mono(20, .black)).foregroundColor(theme.text)
                            Text(selected.bundleID).font(.mono(10)).foregroundColor(theme.dim)
                            Text(lastUsedText(selected.lastUsed)).font(.mono(10)).foregroundColor(theme.dim)
                        }
                    }
                    Text("O QUE VAI SER REMOVIDO").font(.mono(11, .bold)).foregroundColor(theme.dim)
                    ScrollView {
                        VStack(spacing: 4) {
                            row(theme, checked: true, title: "\(selected.name).app", subtitle: "O aplicativo", size: selected.size, toggle: nil)
                            if store.isScanningLeftovers {
                                HStack { ProgressView().controlSize(.small); Text("Procurando restos…").font(.mono(11)).foregroundColor(theme.dim) }
                            }
                            ForEach(store.leftovers) { item in
                                row(theme, checked: store.selectedLeftovers.contains(item.id),
                                    title: item.url.lastPathComponent,
                                    subtitle: "\(item.place) • \((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)",
                                    size: item.size) {
                                    if store.selectedLeftovers.contains(item.id) { store.selectedLeftovers.remove(item.id) } else { store.selectedLeftovers.insert(item.id) }
                                }
                            }
                            if !store.isScanningLeftovers && store.leftovers.isEmpty {
                                Text("Nenhum resto encontrado. Este app é organizado! 👾")
                                    .font(.mono(11)).foregroundColor(theme.dim)
                            }
                        }
                    }
                    HStack {
                        Text("Total: \(formatBytes(store.totalToRemove))")
                            .font(.mono(16, .black)).foregroundColor(theme.text)
                        Spacer()
                        Button {
                            confirm = true
                        } label: {
                            Label("Desinstalar", systemImage: "trash")
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                        .disabled(store.isScanningLeftovers)
                    }
                } else {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "hand.point.left.fill").font(.system(size: 34)).foregroundColor(theme.primary)
                        Text("Escolha um app na lista").font(.mono(14, .bold)).foregroundColor(theme.text)
                        Text("Os maiores aparecem primeiro. Apps da Apple não aparecem, por segurança.")
                            .font(.mono(10)).foregroundColor(theme.dim)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onAppear { if store.apps.isEmpty { store.load() } }
        .alert("Desinstalar \(store.selectedApp?.name ?? "")?", isPresented: $confirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Desinstalar", role: .destructive) { store.uninstall(history: history) }
        } message: {
            Text("O app será fechado e ele e os restos marcados vão para a Lixeira (\(formatBytes(store.totalToRemove))). Dá para recuperar até esvaziar a Lixeira.")
        }
    }

    private func lastUsedText(_ date: Date?) -> String {
        guard let date = date else { return "Uso: desconhecido" }
        let days = Int(Date().timeIntervalSince(date) / 86_400)
        return days <= 0 ? "Usado hoje" : "Último uso há \(days) dias"
    }

    private func row(_ theme: Theme, checked: Bool, title: String, subtitle: String, size: Int64, toggle: (() -> Void)?) -> some View {
        HStack(spacing: 8) {
            if let toggle = toggle {
                NeonCheckBox(theme: theme, state: checked ? .on : .off, action: toggle)
            } else {
                Image(systemName: "lock.fill").foregroundColor(theme.primary).frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.mono(11, .semibold)).foregroundColor(theme.text).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.mono(9)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(formatBytes(size)).font(.mono(11)).foregroundColor(theme.text)
        }
        .padding(6)
    }
}
