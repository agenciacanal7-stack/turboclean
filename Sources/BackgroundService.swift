import SwiftUI
import AppKit
import UserNotifications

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
    weak var history: HistoryStore?
    weak var app: AppState?
    weak var organizer: OrganizerStore?

    /// Categorias que a limpeza automática usa: só lixo que o Mac recria sozinho.
    static let autoCategories: Set<String> = ["browsers", "appcaches", "sandboxcaches", "chromiumcaches", "logs", "temp", "developer"]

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
        guard let history = history else { return }
        let protected = app?.protectedFolders ?? []
        for folder in watched where folder.enabled {
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            if organizer?.validate(folder.url) != nil { continue }
            // Só arquivos parados há pelo menos 2 minutos (evita mexer em downloads em andamento).
            let moves = OrganizerStore.computePlan(folder: folder.url, mode: folder.organizeMode, rules: organizer?.rules ?? SubjectRule.defaults, unmatchedToOthers: false, minAge: 120)
            guard !moves.isEmpty else { continue }
            let result = OrganizerStore.perform(moves, in: folder.url, protected: protected)
            if !result.records.isEmpty {
                history.add(HistoryEntry(
                    date: Date(), kind: .organize,
                    title: "Organização automática: \(folder.url.lastPathComponent)",
                    detail: "\(result.records.count) arquivos arrumados em segundo plano",
                    bytes: moves.reduce(0) { $0 + $1.size },
                    moves: result.records, createdFolders: result.created
                ))
            }
        }
    }

    // MARK: - Avisos

    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
