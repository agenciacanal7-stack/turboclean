import SwiftUI
import AppKit
import UserNotifications

// MARK: - Notificações nativas do macOS (aparecem sobre outros apps e abrem o TurboClean ao clicar)

final class SystemNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SystemNotifier()

    @MainActor weak var app: AppState?
    @MainActor var openMainWindow: (() -> Void)?

    private override init() { super.init() }

    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    func configure() {
        guard isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    func post(id: String = UUID().uuidString, title: String, body: String, section: AppSection? = nil) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if #available(macOS 12.0, *) {
            content.interruptionLevel = .timeSensitive
        }
        if let section {
            content.userInfo = ["section": section.rawValue]
        }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    /// Garante que o banner apareça na tela mesmo com o TurboClean em primeiro ou segundo plano.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// Ao clicar na notificação, ativa o TurboClean, traz a janela para frente e abre a tela correspondente.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let sectionRaw = response.notification.request.content.userInfo["section"] as? String
        Task { @MainActor in
            if let sectionRaw, let target = AppSection(rawValue: sectionRaw) {
                self.app?.section = target
            }
            NSApp.activate(ignoringOtherApps: true)
            if let mainWindow = NSApp.windows.first(where: { $0.canBecomeMain && $0.title == "TurboClean" })
                ?? NSApp.windows.first(where: { $0.canBecomeMain && $0.level == .normal }) {
                if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
                mainWindow.makeKeyAndOrderFront(nil)
            } else {
                self.openMainWindow?()
            }
        }
        completionHandler()
    }
}

struct WatchedFolder: Codable, Identifiable, Hashable {
    var id = UUID()
    var path: String
    var mode: String = OrganizeMode.type.rawValue
    var enabled = true

    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
    var organizeMode: OrganizeMode { OrganizeMode(rawValue: mode) ?? .type }
}

/// Trabalho em segundo plano: limpeza automática quando o disco enche e organização automática de pastas.
@MainActor
final class BackgroundService: ObservableObject {
    @Published var autoCleanEnabled: Bool { didSet { save() } }
    @Published var thresholdGB: Double { didSet { save() } }
    @Published var autoCleanTrash: Bool { didSet { save() } }
    @Published var watched: [WatchedFolder] { didSet { save() } }
    @Published private(set) var lastAutoClean: Date?
    @Published private(set) var isQuickCleaning = false
    @Published var lastMessage: String?

    private var timer: Timer?
    private var isOrganizingWatched = false
    weak var history: HistoryStore?
    weak var app: AppState?
    weak var organizer: OrganizerStore?

    /// Categorias que a limpeza automática usa: só lixo seguro que o Mac recria sozinho (sem tocar em caches pesados de dev).
    static let autoCategories: Set<String> = ["browsers", "appcaches", "sandboxcaches", "chromiumcaches", "systemcaches", "logs", "temp", "partialdownloads"]

    init() {
        let d = UserDefaults.standard
        autoCleanEnabled = d.object(forKey: "autoCleanEnabled") as? Bool ?? true
        thresholdGB = d.object(forKey: "autoCleanThresholdGB") as? Double ?? 5
        autoCleanTrash = d.object(forKey: "autoCleanTrash") as? Bool ?? false
        if let data = d.data(forKey: "watchedFolders"), let list = try? JSONDecoder().decode([WatchedFolder].self, from: data) {
            watched = list
        } else {
            watched = []
        }
        lastAutoClean = d.object(forKey: "lastAutoClean") as? Date
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(autoCleanEnabled, forKey: "autoCleanEnabled")
        d.set(thresholdGB, forKey: "autoCleanThresholdGB")
        d.set(autoCleanTrash, forKey: "autoCleanTrash")
        if let data = try? JSONEncoder().encode(watched) { d.set(data, forKey: "watchedFolders") }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            self.tick()
        }
    }

    func tick() {
        organizeWatched()
        checkDisk()
    }

    // MARK: - Limpeza automática

    private func rootFree() -> Int64? {
        let url = URL(fileURLWithPath: "/")
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else { return nil }
        return v.volumeAvailableCapacityForImportantUsage
    }

    private func checkDisk() {
        guard autoCleanEnabled, !isQuickCleaning, let free = rootFree() else { return }
        let limit = Int64(thresholdGB * 1_073_741_824)
        guard free < limit else { return }
        if let last = lastAutoClean, Date().timeIntervalSince(last) < 6 * 3600 { return }
        quickClean(automatic: true)
    }

    /// Limpeza rápida e silenciosa: caches, logs e temporários (e a Lixeira, se você ligou essa opção).
    func quickClean(automatic: Bool) {
        guard !isQuickCleaning else { return }
        isQuickCleaning = true
        var ids = Self.autoCategories
        if autoCleanTrash { ids.insert("trash") }
        let defs = CategoryCatalog.internalDisk().filter { ids.contains($0.id) }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        let protected = app?.protectedFolders ?? []
        if !automatic { SoundFX.shared.play(.turbo) }
        Task {
            let freed = await Task.detached(priority: .utility) { () -> Int64 in
                var total: Int64 = 0
                for def in defs {
                    let result = DiskScanner.scan(def, runningBundleIDs: running, protected: protected)
                    for item in result.items where !item.inUse {
                        total += DiskScanner.remove(item, definition: def, safeMode: true, protected: protected).freed
                    }
                }
                return total
            }.value
            self.isQuickCleaning = false
            self.lastAutoClean = Date()
            UserDefaults.standard.set(self.lastAutoClean, forKey: "lastAutoClean")
            let title = automatic ? "Limpeza automática (disco quase cheio)" : "Limpeza rápida pela barra"
            self.history?.add(HistoryEntry(date: Date(), kind: .clean, title: title, detail: "Caches, registros e temporários", bytes: freed))
            self.lastMessage = "\(title): \(formatBytes(freed)) liberados."
            self.app?.refreshVolumes()
            self.notify(title: automatic ? "TurboClean limpou sozinho ⚡" : "Limpeza rápida concluída ⚡",
                        body: "\(formatBytes(freed)) liberados. Seu Mac agradece.")
            if !automatic { SoundFX.shared.play(.success) }
        }
    }

    // MARK: - Organização automática

    func addWatched(_ url: URL, mode: OrganizeMode) {
        let path = url.standardizedFileURL.path
        guard !watched.contains(where: { $0.path == path }) else { return }
        watched.append(WatchedFolder(path: path, mode: mode.rawValue))
        organizeWatched()
    }

    func organizeWatched() {
        guard !isOrganizingWatched, let history = history else { return }
        let protected = app?.protectedFolders ?? []
        let rules = organizer?.rules ?? SubjectRule.defaults
        let activeFolders = watched.filter { folder in
            folder.enabled && FileManager.default.fileExists(atPath: folder.path) && organizer?.validate(folder.url) == nil
        }
        guard !activeFolders.isEmpty else { return }
        isOrganizingWatched = true

        Task {
            let entries = await Task.detached(priority: .utility) { () -> [HistoryEntry] in
                var createdEntries: [HistoryEntry] = []
                for folder in activeFolders {
                    // Só arquivos parados há pelo menos 2 minutos (evita mexer em downloads em andamento).
                    let moves = OrganizerStore.computePlan(folder: folder.url, mode: folder.organizeMode, rules: rules, unmatchedToOthers: false, minAge: 120)
                    guard !moves.isEmpty else { continue }
                    let result = OrganizerStore.perform(moves, in: folder.url, protected: protected)
                    if !result.records.isEmpty {
                        createdEntries.append(HistoryEntry(
                            date: Date(), kind: .organize,
                            title: "Organização automática: \(folder.url.lastPathComponent)",
                            detail: "\(result.records.count) arquivos arrumados em segundo plano",
                            bytes: moves.reduce(0) { $0 + $1.size },
                            moves: result.records, createdFolders: result.created
                        ))
                    }
                }
                return createdEntries
            }.value
            for entry in entries {
                history.add(entry)
            }
            self.isOrganizingWatched = false
        }
    }

    // MARK: - Avisos

    func requestNotifications() {
        SystemNotifier.shared.configure()
    }

    private func notify(title: String, body: String, section: AppSection = .clean) {
        SystemNotifier.shared.post(title: title, body: body, section: section)
    }
}
