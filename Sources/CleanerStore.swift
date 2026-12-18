import SwiftUI
import AppKit

struct CleanReport {
    let freed: Int64
    let movedToTrash: Int64
    let failures: Int
    var scoreBefore: Double = 0
    var scoreAfter: Double = 0
}

/// O macOS deixa este app ler pastas protegidas (Lixeira, WhatsApp…)?
func hasFullDiskAccess() -> Bool {
    let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash").path
    return (try? FileManager.default.contentsOfDirectory(atPath: trash)) != nil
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
    @Published private(set) var cleanProgress: Double = 0
    @Published private(set) var freedSoFar: Int64 = 0
    @Published private(set) var currentItemName = ""
    @Published private(set) var fullDiskAccess = hasFullDiskAccess()
    @Published private(set) var localSnapshotsCount = 0
    @Published private(set) var isThinningSnapshots = false
    @Published private(set) var isAIPicking = false
    @Published var aiPickSummary: String?

    /// Confere de novo (ao voltar dos Ajustes do Sistema).
    func refreshAccess() { fullDiskAccess = hasFullDiskAccess() }

    func resultsIn(_ group: CategoryGroup) -> [CategoryResult] {
        visibleResults
            .filter { $0.definition.group == group }
            .sorted { $0.totalSize > $1.totalSize }
    }

    var isBusy: Bool { isScanning || isCleaning }

    /// L9: Esconde o que está vazio ou menor que 1 MB (exceto quando precisa de permissão ou são pastas vazias encontradas).
    var visibleResults: [CategoryResult] {
        results.filter { r in
            if r.needsPermission { return true }
            if r.definition.id == "emptyfolders" { return !r.items.isEmpty }
            return r.totalSize >= 1_048_576
        }
    }

    var totalSize: Int64 { visibleResults.reduce(0) { $0 + $1.totalSize } }

    private var allItems: [CleanItem] { visibleResults.flatMap { $0.items } }

    var selectedEntries: [(definition: CategoryDefinition, item: CleanItem)] {
        visibleResults.flatMap { result in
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
        SoundFX.shared.play(.scanTick, minInterval: 0.05)
        logLines.append(line)
        if logLines.count > 60 { logLines.removeFirst(logLines.count - 60) }
    }

    // MARK: - Snapshots do Time Machine (L5)

    func refreshSnapshots() {
        Task {
            let count = await Task.detached(priority: .utility) { () -> Int in
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
                p.arguments = ["listlocalsnapshots", "/"]
                let out = Pipe()
                p.standardOutput = out
                p.standardError = Pipe()
                do {
                    try p.run()
                    p.waitUntilExit()
                    let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    return text.split(separator: "\n").filter { $0.contains("com.apple.TimeMachine.") }.count
                } catch {
                    return 0
                }
            }.value
            self.localSnapshotsCount = count
        }
    }

    func thinSnapshots(history: HistoryStore) {
        guard !isThinningSnapshots else { return }
        isThinningSnapshots = true
        SoundFX.shared.play(.turbo)
        Task {
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                let cmd = "tmutil thinlocalsnapshots / 999999999999 4"
                let escaped = cmd.replacingOccurrences(of: "\"", with: "\\\"")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", "do shell script \"\(escaped)\" with administrator privileges"]
                do {
                    try p.run()
                    p.waitUntilExit()
                    return p.terminationStatus == 0
                } catch {
                    return false
                }
            }.value
            if ok {
                SoundFX.shared.play(.success)
                self.trashMessage = "Snapshots do Time Machine liberados com sucesso."
                history.add(HistoryEntry(date: Date(), kind: .clean, title: "Snapshots do Time Machine", detail: "Limpeza de snapshots locais", bytes: 0))
            } else {
                SoundFX.shared.play(.error)
                self.trashMessage = "Não deu para liberar os snapshots agora. Se a senha foi cancelada, é só tentar de novo."
            }
            self.isThinningSnapshots = false
            self.refreshSnapshots()
        }
    }

    // MARK: - Análise

    func scan(volume: VolumeInfo?, protected: [String]) {
        guard !isBusy else { return }
        isScanning = true
        fullDiskAccess = hasFullDiskAccess()
        results = []
        logLines = []
        aiPickSummary = nil
        progressText = "Preparando a análise…"
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        let definitions = CategoryCatalog.all(for: volume)
        let volumeID = volume?.id
        if volume?.isRoot ?? true { refreshSnapshots() } else { localSnapshotsCount = 0 }
        log("> TURBOCLEAN SCAN v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
        log("> DISCO: \(volume?.name.uppercased() ?? "INTERNO")")

        Task {
            // Concorrência limitada (máx. 6 categorias simultâneas) para evitar sobrecarga de I/O.
            let rawResults: [CategoryResult] = await Task.detached(priority: .userInitiated) {
                let maxConcurrent = 6
                return await withTaskGroup(of: (Int, CategoryResult).self) { group in
                    var nextIndex = 0
                    var ordered = Array<CategoryResult?>(repeating: nil, count: definitions.count)
                    for _ in 0..<min(maxConcurrent, definitions.count) {
                        let idx = nextIndex
                        let def = definitions[idx]
                        nextIndex += 1
                        group.addTask {
                            (idx, DiskScanner.scan(def, runningBundleIDs: running, protected: protected))
                        }
                    }
                    for await (idx, res) in group {
                        ordered[idx] = res
                        if nextIndex < definitions.count {
                            let launchIdx = nextIndex
                            let def = definitions[launchIdx]
                            nextIndex += 1
                            group.addTask {
                                (launchIdx, DiskScanner.scan(def, runningBundleIDs: running, protected: protected))
                            }
                        }
                    }
                    return ordered.compactMap { $0 }
                }
            }.value

            // Deduplicação canônica entre categorias para nunca contar ou limpar o mesmo caminho duas vezes.
            var seenCanonical = Set<String>()
            var collected: [CategoryResult] = []
            for var result in rawResults {
                self.progressText = "Analisando: \(result.definition.title)…"
                self.log("> VARRENDO \(result.definition.title.uppercased())…")
                result.items = result.items.filter { item in
                    let canonical = DiskScanner.resolved(item.url)
                    return seenCanonical.insert(canonical).inserted
                }
                if !result.items.isEmpty { SoundFX.shared.play(.found, minInterval: 0.15) }
                for item in result.items.prefix(8) {
                    self.log("  [+] \(formatBytes(item.size).padding(toLength: 10, withPad: " ", startingAt: 0)) \(item.subtitle)")
                }
                if result.items.count > 8 {
                    self.log("  … e mais \(result.items.count - 8) itens")
                }
                if result.needsPermission {
                    self.log("  [!] SEM PERMISSÃO PARA LER ESTA PASTA")
                }
                collected.append(result)
            }
            self.results = collected

            var defaultSelection = Set<String>()
            for result in self.visibleResults where result.definition.selectedByDefault && !result.needsPermission {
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
            GameStore.shared.event(.scan)
            DiskForecast.shared.sample()
        }
    }

    // MARK: - Limpeza

    func clean(volume: VolumeInfo?, safeMode: Bool, protected: [String], history: HistoryStore) {
        guard !isBusy else { return }
        let work = selectedEntries
        guard !work.isEmpty else { return }
        isCleaning = true
        lastReport = nil
        cleanProgress = 0
        freedSoFar = 0
        let junkBefore = totalSize
        let selectedBytes = selectedSize
        let scoreBefore = healthScore(volume: volume, junk: junkBefore)
        SoundFX.shared.play(.turbo)
        log("> INICIANDO LIMPEZA…")

        Task {
            var freed: Int64 = 0
            var trashed: Int64 = 0
            var failures = 0
            for (index, entry) in work.enumerated() {
                let definition = entry.definition
                let item = entry.item
                self.progressText = "Limpando \(index + 1) de \(work.count): \(item.name)"
                self.currentItemName = item.name
                self.cleanProgress = Double(index) / Double(work.count)
                let outcome = await Task.detached(priority: .userInitiated) {
                    DiskScanner.remove(item, definition: definition, safeMode: safeMode, protected: protected)
                }.value
                if DiskScanner.effectiveMode(for: definition, safeMode: safeMode) == .moveToTrash {
                    trashed += outcome.freed
                } else {
                    freed += outcome.freed
                }
                if outcome.failed { failures += 1 }
                self.freedSoFar = freed + trashed
                SoundFX.shared.play(.zap, minInterval: 0.09)
                self.log("  [\(outcome.failed ? "~" : "x")] \(item.name)")
            }
            self.cleanProgress = 1
            var after: VolumeInfo? = volume
            if let v = volume {
                after = VolumeInfo(id: v.id, url: v.url, name: v.name, total: v.total, free: min(v.total, v.free + freed), isRoot: v.isRoot, isInternal: v.isInternal)
            }
            let scoreAfter = healthScore(volume: after, junk: max(0, junkBefore - min(selectedBytes, freed + trashed)))
            let report = CleanReport(freed: freed, movedToTrash: trashed, failures: failures, scoreBefore: scoreBefore, scoreAfter: max(scoreBefore, scoreAfter))
            try? await Task.sleep(nanoseconds: 400_000_000)
            self.lastReport = report
            self.isCleaning = false
            self.showCelebration = true
            SoundFX.shared.play(.success)

            var detail = "\(work.count) itens limpos"
            if trashed > 0 { detail += " • \(formatBytes(trashed)) enviados para a Lixeira" }
            if failures > 0 { detail += " • \(failures) em uso e mantidos" }
            history.add(HistoryEntry(
                date: Date(), kind: .clean,
                title: "Limpeza em \(volume?.name ?? "Disco")",
                detail: detail,
                bytes: freed + trashed
            ))
            if !NSApp.isActive {
                SystemNotifier.shared.post(
                    title: "Limpeza concluída ✨",
                    body: "\(formatBytes(freed + trashed)) liberados em \(volume?.name ?? "Disco"). Clique para ver o resumo.",
                    section: .clean
                )
            }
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
        if safeMode && toTrash > 0 {
            lines.append("")
            lines.append("Modo seguro: itens pessoais vão para a Lixeira e podem ser recuperados até você esvaziá-la.")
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

    private struct AICleanPlan: Decodable {
        let selectedCategoryIDs: [String]
        let summary: String
    }

    /// Seleção inteligente em 1 clique: pede ao Gemini quais categorias limpar com segurança e já marca tudo.
    func aiSmartSelect() {
        guard !isBusy, !isAIPicking, !visibleResults.isEmpty else { return }
        SoundFX.shared.play(.turbo)

        let candidates = visibleResults.filter { !$0.needsPermission && !$0.items.isEmpty }
        guard !candidates.isEmpty else { return }

        // Fallback local imediato se a chave do Gemini não estiver configurada.
        guard GeminiAI.shared.isReady else {
            var picked = Set<String>()
            var pickedTitles: [String] = []
            for r in candidates where r.definition.group == .safe || (!r.definition.personal && r.definition.selectedByDefault) {
                let usable = r.items.filter { !$0.inUse }
                if !usable.isEmpty {
                    pickedTitles.append(r.definition.title)
                    for item in usable { picked.insert(item.id) }
                }
            }
            selected = picked
            aiPickSummary = "Seleção segura local aplicada (\(pickedTitles.count) categorias · \(formatBytes(selectedSize))). Configure o Gemini em Ajustes para análise personalizada."
            SoundFX.shared.play(.success)
            return
        }

        isAIPicking = true
        aiPickSummary = nil

        var lines = ["Categorias encontradas no disco:"]
        for r in candidates {
            let kind = r.definition.group == .safe ? "segura" : "revisar"
            let personal = r.definition.personal ? "pessoal" : "sistema/cache"
            lines.append("- id: \(r.definition.id) | título: \(r.definition.title) | tamanho: \(formatBytes(r.totalSize)) | grupo: \(kind) | tipo: \(personal) | itens: \(r.items.count)")
        }
        let system = """
        Você é o motor de seleção inteligente do TurboClean para o Mac do Micael.
        Escolha os IDs das categorias que valem a pena marcar para limpeza segura agora (priorize caches, logs, temporários e instaladores antigos; evite apagar itens pessoais sensíveis sem revisão).
        Devolva EXATAMENTE um JSON com o formato:
        {"selectedCategoryIDs": ["id1", "id2"], "summary": "1 frase curta (máx. 110 caracteres) explicando o que foi marcado e o ganho."}
        Use apenas IDs presentes na lista fornecida.
        """
        let prompt = lines.joined(separator: "\n")

        Task {
            defer { isAIPicking = false }
            do {
                let plan = try await GeminiAI.shared.askJSON(AICleanPlan.self, prompt: prompt, system: system, temperature: 0.15)
                let chosenIDs = Set(plan.selectedCategoryIDs)
                var picked = Set<String>()
                for r in candidates where chosenIDs.contains(r.definition.id) {
                    for item in r.items where !item.inUse {
                        picked.insert(item.id)
                    }
                }
                if picked.isEmpty {
                    // Segurança: se o modelo devolveu vazio, marca apenas categorias seguras padrão.
                    for r in candidates where r.definition.group == .safe {
                        for item in r.items where !item.inUse { picked.insert(item.id) }
                    }
                }
                self.selected = picked
                self.aiPickSummary = "IA marcou \(formatBytes(self.selectedSize)): \(plan.summary)"
                SoundFX.shared.play(.success)
            } catch {
                self.aiPickSummary = "Não consegui consultar o Gemini agora (\(error.localizedDescription))."
                SoundFX.shared.play(.error)
            }
        }
    }

    // MARK: - Esvaziar Lixeira

    @Published private(set) var trashSize: Int64?
    @Published private(set) var isEmptyingTrash = false
    @Published var trashMessage: String?

    private var trashURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true) }

    /// Todas as pastas de Lixeira acessíveis (Lixeira do usuário + .Trashes/<uid> dos volumes montados).
    nonisolated private static func allTrashURLs() -> [URL] {
        let fm = FileManager.default
        var urls: [URL] = [fm.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)]
        let uid = getuid()
        if let vols = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for vol in vols {
                let t = vol.appendingPathComponent(".Trashes/\(uid)", isDirectory: true)
                if fm.fileExists(atPath: t.path) {
                    urls.append(t)
                }
            }
        }
        return urls
    }

    func refreshTrashSize() {
        Task {
            let size: Int64? = await Task.detached(priority: .utility) { () -> Int64? in
                let fm = FileManager.default
                var total: Int64 = 0
                var canReadAny = false
                for url in Self.allTrashURLs() {
                    if (try? fm.contentsOfDirectory(atPath: url.path)) != nil {
                        canReadAny = true
                        total += DiskScanner.allocatedSize(of: url)
                    }
                }
                return canReadAny ? total : nil
            }.value
            self.trashSize = size
        }
    }

    /// Esvazia a Lixeira de verdade: apaga direto (destravando itens imutáveis se preciso) e usa o Finder como fallback real.
    func emptyTrash(history: HistoryStore, onDone: (() -> Void)? = nil) {
        Task {
            await emptyTrashAsync(history: history)
            onDone?()
        }
    }

    func emptyTrashAsync(history: HistoryStore) async {
        guard !isEmptyingTrash else { return }
        isEmptyingTrash = true
        trashMessage = nil
        SoundFX.shared.play(.turbo)

        do {
            let direct = await Task.detached(priority: .userInitiated) { () -> (readable: Bool, allRemoved: Bool, freed: Int64, remaining: Int) in
                let fm = FileManager.default
                var readable = false
                var allRemoved = true
                var freed: Int64 = 0
                var remaining = 0

                for url in Self.allTrashURLs() {
                    guard let names = try? fm.contentsOfDirectory(atPath: url.path) else { continue }
                    readable = true
                    let before = DiskScanner.allocatedSize(of: url)
                    for name in names where name != ".DS_Store" {
                        let itemURL = url.appendingPathComponent(name)
                        do {
                            try fm.removeItem(at: itemURL)
                        } catch {
                            // Tenta remover trava imutável (uchg) caso o arquivo esteja bloqueado
                            try? fm.setAttributes([.immutable: false], ofItemAtPath: itemURL.path)
                            do {
                                try fm.removeItem(at: itemURL)
                            } catch {
                                allRemoved = false
                            }
                        }
                    }
                    let after = DiskScanner.allocatedSize(of: url)
                    freed += max(0, before - after)
                    let left = ((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0 != ".DS_Store" }
                    remaining += left.count
                }
                return (readable, allRemoved && remaining == 0, freed, remaining)
            }.value

            var freed = direct.freed
            var success = direct.readable && direct.allRemoved
            var finderErrorText: String?

            // Se não deu para ler a Lixeira (sem Acesso Total ao Disco) OU sobrou algum arquivo travado, pede ao Finder.
            if !success {
                let finderResult = await Task.detached(priority: .userInitiated) { () -> (ok: Bool, error: String?) in
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                    p.arguments = ["-e", "tell application \"Finder\" to empty trash"]
                    let errPipe = Pipe()
                    p.standardError = errPipe
                    p.standardOutput = Pipe()
                    do {
                        try p.run()
                        p.waitUntilExit()
                        if p.terminationStatus == 0 {
                            return (true, nil)
                        }
                        let msg = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                        return (false, msg.trimmingCharacters(in: .whitespacesAndNewlines))
                    } catch {
                        return (false, error.localizedDescription)
                    }
                }.value

                if finderResult.ok {
                    // Confere se realmente esvaziou quando temos permissão de leitura
                    let stillLeft = await Task.detached(priority: .utility) { () -> Int in
                        let fm = FileManager.default
                        var count = 0
                        for url in Self.allTrashURLs() {
                            if let items = try? fm.contentsOfDirectory(atPath: url.path) {
                                count += items.filter { $0 != ".DS_Store" }.count
                            }
                        }
                        return count
                    }.value
                    success = (stillLeft == 0)
                    if success && freed == 0 {
                        freed = self.trashSize ?? 0
                    }
                } else {
                    finderErrorText = finderResult.error
                    success = false
                }
            }

            if success {
                SoundFX.shared.play(.success)
                self.trashMessage = freed > 0 ? "Lixeira esvaziada: \(formatBytes(freed)) liberados." : "Lixeira esvaziada."
                history.add(HistoryEntry(date: Date(), kind: .clean, title: "Esvaziou a Lixeira", detail: "Lixeira do Mac", bytes: freed))
            } else {
                SoundFX.shared.play(.error)
                if let err = finderErrorText, !err.isEmpty {
                    self.trashMessage = "Não consegui esvaziar a Lixeira. Libere “Acesso Total ao Disco” ou “Automação → Finder” nos Ajustes do Sistema."
                } else {
                    self.trashMessage = "Alguns itens da Lixeira ainda estão em uso ou bloqueados. Feche os apps abertos e tente de novo."
                }
            }
            self.isEmptyingTrash = false
            self.refreshTrashSize()
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
