import SwiftUI
import AppKit

struct CleanReport {
    let freed: Int64
    let movedToTrash: Int64
    let failures: Int
}

@MainActor
final class CleanerStore: ObservableObject {
    @Published private(set) var results: [CategoryResult] = []
    @Published var selected: Set<String> = []
    @Published private(set) var isScanning = false
    @Published private(set) var isCleaning = false
    @Published private(set) var progressText = ""
    @Published private(set) var logLines: [String] = []
    @Published var lastReport: CleanReport?
    @Published var showCelebration = false
    @Published private(set) var scannedVolumeID: String?
    @Published private(set) var lastScanDate: Date?

    var isBusy: Bool { isScanning || isCleaning }

    var visibleResults: [CategoryResult] {
        results.filter { !($0.definition.hideWhenEmpty && $0.items.isEmpty && !$0.needsPermission) }
    }

    var totalSize: Int64 { results.reduce(0) { $0 + $1.totalSize } }

    private var allItems: [CleanItem] { results.flatMap { $0.items } }

    var selectedEntries: [(definition: CategoryDefinition, item: CleanItem)] {
        results.flatMap { result in
            result.items
                .filter { selected.contains($0.id) }
                .map { (definition: result.definition, item: $0) }
        }
    }

    var selectedSize: Int64 { selectedEntries.reduce(0) { $0 + $1.item.size } }
    var selectedCount: Int { selectedEntries.count }

    var allSelected: Bool {
        let items = allItems
        return !items.isEmpty && items.allSatisfy { selected.contains($0.id) }
    }

    private func log(_ line: String) {
        logLines.append(line)
        if logLines.count > 60 { logLines.removeFirst(logLines.count - 60) }
    }

    // MARK: - Análise

    func scan(volume: VolumeInfo?, protected: [String]) {
        guard !isBusy else { return }
        isScanning = true
        results = []
        logLines = []
        progressText = "Preparando a análise…"
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        let definitions = CategoryCatalog.all(for: volume)
        let volumeID = volume?.id
        log("> TURBOCLEAN SCAN v1.0")
        log("> DISCO: \(volume?.name.uppercased() ?? "INTERNO")")

        Task {
            var collected: [CategoryResult] = []
            for definition in definitions {
                self.progressText = "Analisando: \(definition.title)…"
                self.log("> VARRENDO \(definition.title.uppercased())…")
                let result = await Task.detached(priority: .userInitiated) {
                    DiskScanner.scan(definition, runningBundleIDs: running, protected: protected)
                }.value
                for item in result.items.prefix(8) {
                    self.log("  [+] \(formatBytes(item.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(item.subtitle)")
                    try? await Task.sleep(nanoseconds: 25_000_000)
                }
                if result.items.count > 8 {
                    self.log("  … e mais \(result.items.count - 8) itens")
                }
                if result.needsPermission {
                    self.log("  [!] SEM PERMISSÃO PARA LER ESTA PASTA")
                }
                collected.append(result)
                self.results = collected
            }

            var defaultSelection = Set<String>()
            for result in collected where result.definition.selectedByDefault {
                for item in result.items where !item.inUse {
                    defaultSelection.insert(item.id)
                }
            }
            self.selected = defaultSelection
            self.isScanning = false
            self.scannedVolumeID = volumeID
            self.lastScanDate = Date()
            self.progressText = ""
            self.log("> ANÁLISE CONCLUÍDA: \(formatBytes(self.totalSize)) ENCONTRADOS")
        }
    }

    // MARK: - Limpeza

    func clean(volume: VolumeInfo?, safeMode: Bool, protected: [String], history: HistoryStore) {
        guard !isBusy else { return }
        let work = selectedEntries
        guard !work.isEmpty else { return }
        isCleaning = true
        lastReport = nil
        log("> INICIANDO LIMPEZA…")

        Task {
            var freed: Int64 = 0
            var trashed: Int64 = 0
            var failures = 0
            for (index, entry) in work.enumerated() {
                let definition = entry.definition
                let item = entry.item
                self.progressText = "Limpando \(index + 1) de \(work.count): \(item.name)"
                let outcome = await Task.detached(priority: .userInitiated) {
                    DiskScanner.remove(item, definition: definition, safeMode: safeMode, protected: protected)
                }.value
                if DiskScanner.effectiveMode(for: definition, safeMode: safeMode) == .moveToTrash {
                    trashed += outcome.freed
                } else {
                    freed += outcome.freed
                }
                if outcome.failed { failures += 1 }
                self.log("  [\(outcome.failed ? "~" : "x")] \(item.name)")
            }
            let report = CleanReport(freed: freed, movedToTrash: trashed, failures: failures)
            self.lastReport = report
            self.isCleaning = false
            self.showCelebration = true

            var detail = "\(work.count) itens limpos"
            if trashed > 0 { detail += " • \(formatBytes(trashed)) enviados para a Lixeira" }
            if failures > 0 { detail += " • \(failures) em uso e mantidos" }
            history.add(HistoryEntry(
                date: Date(), kind: .clean,
                title: "Limpeza em \(volume?.name ?? "Disco")",
                detail: detail,
                bytes: freed + trashed
            ))
            self.scan(volume: volume, protected: protected)
        }
    }

    func confirmationMessage(safeMode: Bool) -> String {
        var permanent: Int64 = 0
        var emptyTrash: Int64 = 0
        var toTrash: Int64 = 0
        for entry in selectedEntries {
            let mode = DiskScanner.effectiveMode(for: entry.definition, safeMode: safeMode)
            if entry.definition.id == "trash" || entry.definition.id == "voltrash" {
                emptyTrash += entry.item.size
            } else if mode == .moveToTrash {
                toTrash += entry.item.size
            } else {
                permanent += entry.item.size
            }
        }
        var lines: [String] = []
        if toTrash > 0 {
            lines.append("• Enviar \(formatBytes(toTrash)) para a Lixeira (dá para recuperar).")
        }
        if permanent > 0 {
            lines.append("• Apagar \(formatBytes(permanent)) de arquivos que o Mac recria sozinho.")
        }
        if emptyTrash > 0 {
            lines.append("• Esvaziar \(formatBytes(emptyTrash)) da Lixeira. Isso não pode ser desfeito.")
        }
        if safeMode {
            lines.append("")
            lines.append("Modo seguro ligado: o que for para a Lixeira pode ser recuperado até você esvaziá-la.")
        }
        lines.append("")
        lines.append("Documentos, fotos, músicas, senhas e arquivos do sistema nunca são tocados.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Seleção

    func isSelected(_ item: CleanItem) -> Bool { selected.contains(item.id) }

    func toggle(_ item: CleanItem) {
        if selected.contains(item.id) {
            selected.remove(item.id)
        } else {
            selected.insert(item.id)
        }
    }

    func state(of result: CategoryResult) -> CheckState {
        let count = result.items.filter { selected.contains($0.id) }.count
        if count == 0 { return .off }
        return count == result.items.count ? .on : .mixed
    }

    func toggleCategory(_ result: CategoryResult) {
        if state(of: result) == .on {
            for item in result.items { selected.remove(item.id) }
        } else {
            for item in result.items { selected.insert(item.id) }
        }
    }

    func selectAll() { selected = Set(allItems.map { $0.id }) }
    func deselectAll() { selected.removeAll() }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
