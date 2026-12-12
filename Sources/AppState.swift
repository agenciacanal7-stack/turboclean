import SwiftUI
import AppKit

// MARK: - Seções do menu lateral

enum AppSection: String, CaseIterable, Identifiable {
    case home, assistant, dashboard, clean, macnovo, large, crossdupes, similar, diskmap, organizer, move, search, monitor, diskhealth, startup, uninstaller, workshop, arcade, history, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Início"
        case .assistant: return "Robô IA"
        case .dashboard: return "Central de Comando"
        case .clean: return "Limpeza"
        case .macnovo: return "Modo Mac Novo"
        case .crossdupes: return "Cópias entre HDs"
        case .move: return "Mudança para o HD"
        case .search: return "Busca por conteúdo"
        case .large: return "Grandes e Duplicados"
        case .similar: return "Fotos Parecidas"
        case .diskmap: return "Mapa do Disco"
        case .organizer: return "Organizador"
        case .monitor: return "Monitor ao Vivo"
        case .diskhealth: return "Saúde do Disco"
        case .startup: return "Inicialização"
        case .uninstaller: return "Desinstalador"
        case .workshop: return "Oficina"
        case .arcade: return "Fliperama"
        case .history: return "Histórico"
        case .settings: return "Ajustes"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .assistant: return "brain.head.profile"
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .clean: return "sparkles"
        case .macnovo: return "wand.and.stars"
        case .crossdupes: return "externaldrive.badge.checkmark"
        case .move: return "shippingbox.fill"
        case .search: return "text.magnifyingglass"
        case .large: return "doc.on.doc"
        case .similar: return "photo.stack"
        case .diskmap: return "chart.pie"
        case .organizer: return "folder.badge.gearshape"
        case .monitor: return "waveform.path.ecg"
        case .diskhealth: return "stethoscope"
        case .startup: return "power"
        case .uninstaller: return "xmark.app"
        case .workshop: return "wrench.and.screwdriver.fill"
        case .arcade: return "gamecontroller.fill"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }

    static let groups: [(title: String, sections: [AppSection])] = [
        ("", [.home, .assistant, .dashboard]),
        ("LIMPAR", [.clean, .macnovo, .large, .crossdupes, .similar, .uninstaller]),
        ("ORGANIZAR", [.organizer, .search, .move]),
        ("DISCOS", [.diskmap, .diskhealth]),
        ("DESEMPENHO", [.monitor, .workshop, .startup]),
        ("MISSÕES", [.arcade, .history, .settings]),
    ]
}

// MARK: - Discos

struct VolumeInfo: Identifiable, Hashable {
    let id: String
    let url: URL
    let name: String
    let total: Int64
    let free: Int64
    let isRoot: Bool
    let isInternal: Bool

    var used: Int64 { max(0, total - free) }
    var freeFraction: Double { total > 0 ? Double(free) / Double(total) : 0 }

    var symbol: String {
        if isRoot { return "internaldrive.fill" }
        return isInternal ? "internaldrive" : "externaldrive.fill"
    }

    static func load() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeIsInternalKey, .volumeIsBrowsableKey,
            .volumeIsRootFileSystemKey, .volumeIsReadOnlyKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var result: [VolumeInfo] = []
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if v.volumeIsBrowsable == false { continue }
            let isRoot = v.volumeIsRootFileSystem == true || url.path == "/"
            if !isRoot && v.volumeIsReadOnly == true { continue }
            let total = Int64(v.volumeTotalCapacity ?? 0)
            guard total > 0 else { continue }
            let important = v.volumeAvailableCapacityForImportantUsage ?? 0
            let free = important > 0 ? important : Int64(v.volumeAvailableCapacity ?? 0)
            result.append(VolumeInfo(
                id: url.path,
                url: url,
                name: v.volumeLocalizedName ?? v.volumeName ?? url.lastPathComponent,
                total: total,
                free: free,
                isRoot: isRoot,
                isInternal: v.volumeIsInternal ?? false
            ))
        }
        return result.sorted { a, b in
            if a.isRoot != b.isRoot { return a.isRoot }
            return a.name < b.name
        }
    }
}

// MARK: - Estado geral do app

@MainActor
final class AppState: ObservableObject {
    @Published var section: AppSection = .home
    @Published var volumes: [VolumeInfo] = []
    @Published var selectedVolumeID: String = "/"
    @Published var showBoot = true
    @Published var showTour = !UserDefaults.standard.bool(forKey: "tourDone")
    @Published var showCockpit = false
    @Published var showTurbo = false

    @Published var themeKind: ThemeKind {
        didSet { UserDefaults.standard.set(themeKind.rawValue, forKey: "theme") }
    }
    @Published var safeMode: Bool {
        didSet { UserDefaults.standard.set(safeMode, forKey: "safeMode") }
    }
    @Published var protectedFolders: [String] {
        didSet { UserDefaults.standard.set(protectedFolders, forKey: "protectedFolders") }
    }
    @Published var bootEnabled: Bool {
        didSet { UserDefaults.standard.set(bootEnabled, forKey: "bootEnabled") }
    }

    var theme: Theme { Theme.make(themeKind) }

    init() {
        let d = UserDefaults.standard
        // 4.0: o visual novo (Console Vintage) entra uma vez; depois vale a escolha do Micael.
        if !d.bool(forKey: "v4DesignApplied") {
            d.set(true, forKey: "v4DesignApplied")
            d.set(ThemeKind.vintage.rawValue, forKey: "theme")
        }
        themeKind = ThemeKind(rawValue: d.string(forKey: "theme") ?? "") ?? .vintage
        safeMode = d.object(forKey: "safeMode") as? Bool ?? true
        protectedFolders = d.stringArray(forKey: "protectedFolders") ?? []
        bootEnabled = d.object(forKey: "bootEnabled") as? Bool ?? true
        showBoot = bootEnabled
        if let start = d.string(forKey: "startSection"), let sec = AppSection(rawValue: start) {
            section = sec
        }
        refreshVolumes()
    }

    var selectedVolume: VolumeInfo? {
        volumes.first { $0.id == selectedVolumeID } ?? volumes.first
    }

    func refreshVolumes() {
        volumes = VolumeInfo.load()
        if !volumes.contains(where: { $0.id == selectedVolumeID }) {
            selectedVolumeID = volumes.first?.id ?? "/"
        }
    }

    func isProtected(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return protectedFolders.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    func addProtectedFolder() {
        if let url = chooseFolder(message: "Escolha uma pasta que o TurboClean nunca pode tocar") {
            let path = url.standardizedFileURL.path
            if !protectedFolders.contains(path) { protectedFolders.append(path) }
        }
    }

    func chooseFolder(message: String, startAt: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.message = message
        panel.prompt = "Escolher"
        if let startAt = startAt { panel.directoryURL = startAt }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - Histórico

struct MoveRecord: Codable, Hashable {
    let from: String
    let to: String
}

enum HistoryKind: String, Codable {
    case clean, organize, duplicates

    var label: String {
        switch self {
        case .clean: return "Limpeza"
        case .organize: return "Organização"
        case .duplicates: return "Grandes/Duplicados"
        }
    }

    var symbol: String {
        switch self {
        case .clean: return "sparkles"
        case .organize: return "folder.badge.gearshape"
        case .duplicates: return "doc.on.doc"
        }
    }
}

struct HistoryEntry: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let kind: HistoryKind
    let title: String
    let detail: String
    let bytes: Int64
    var moves: [MoveRecord] = []
    var createdFolders: [String] = []
    var undone = false

    var canUndo: Bool { kind == .organize && !moves.isEmpty && !undone }
}

@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var entries: [HistoryEntry] = []
    @Published var lastUndoMessage: String?

    private let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("TurboClean", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("historico.json")
    }()

    init() { load() }

    var totalFreed: Int64 {
        entries.filter { $0.kind != .organize }.reduce(0) { $0 + $1.bytes }
    }

    var filesOrganized: Int {
        entries.filter { $0.kind == .organize && !$0.undone }.reduce(0) { $0 + $1.moves.count }
    }

    /// Avisa as conquistas/XP a cada nova ação.
    var onAdd: ((HistoryEntry) -> Void)?

    func add(_ entry: HistoryEntry) {
        entries.insert(entry, at: 0)
        save()
        onAdd?(entry)
    }

    func undo(_ entry: HistoryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }), entry.canUndo else { return }
        let fm = FileManager.default
        var restored = 0
        var skipped = 0
        for move in entry.moves.reversed() {
            if fm.fileExists(atPath: move.to) && !fm.fileExists(atPath: move.from) {
                do {
                    try fm.moveItem(atPath: move.to, toPath: move.from)
                    restored += 1
                } catch {
                    skipped += 1
                }
            } else {
                skipped += 1
            }
        }
        // Remove as pastas criadas pela organização, só se ficaram vazias.
        for folder in entry.createdFolders.sorted(by: { $0.count > $1.count }) {
            let contents = (try? fm.contentsOfDirectory(atPath: folder)) ?? ["?"]
            let meaningful = contents.filter { $0 != ".DS_Store" }
            if meaningful.isEmpty {
                try? fm.removeItem(atPath: (folder as NSString).appendingPathComponent(".DS_Store"))
                try? fm.removeItem(atPath: folder)
            }
        }
        entries[index].undone = true
        save()
        lastUndoMessage = skipped == 0
            ? "\(restored) arquivos voltaram para o lugar original."
            : "\(restored) arquivos voltaram. \(skipped) não puderam voltar (foram movidos ou apagados depois)."
    }

    func clear() {
        entries.removeAll()
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        entries = (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
