import SwiftUI
import AppKit
import CryptoKit

struct FoundFile: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let size: Int64
    let modified: Date
}

struct DuplicateGroup: Identifiable, Sendable {
    let id: String
    let files: [FoundFile]  // o primeiro é o "original" (o mais antigo)
    var wasted: Int64 { files.dropFirst().reduce(0) { $0 + $1.size } }
}

enum LargeMode: String, CaseIterable, Identifiable {
    case large, duplicates
    var id: String { rawValue }
    var title: String { self == .large ? "Arquivos grandes" : "Duplicados" }
}

@MainActor
final class LargeFilesStore: ObservableObject {
    @Published var folder: URL = FileManager.default.homeDirectoryForCurrentUser
    @Published var mode: LargeMode = .large
    @Published var minSizeMB: Double = 500
    @Published private(set) var largeFiles: [FoundFile] = []
    @Published private(set) var groups: [DuplicateGroup] = []
    @Published var selected: Set<String> = []
    @Published private(set) var isWorking = false
    @Published private(set) var progressText = ""
    @Published private(set) var hasScanned = false
    @Published var message: String?

    var selectedSize: Int64 {
        let all = largeFiles + groups.flatMap { $0.files }
        var seen = Set<String>()
        var total: Int64 = 0
        for f in all where selected.contains(f.id) && !seen.contains(f.id) {
            seen.insert(f.id)
            total += f.size
        }
        return total
    }

    func scan(protected: [String]) {
        guard !isWorking else { return }
        isWorking = true
        hasScanned = false
        selected = []
        message = nil
        largeFiles = []
        groups = []
        let root = folder
        let minBytes = Int64(minSizeMB * 1_048_576)
        let mode = self.mode
        progressText = "Lendo arquivos…"

        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> [FoundFile] in
                LargeFilesStore.collect(root: root, minBytes: mode == .large ? minBytes : 1_048_576, protected: protected)
            }.value

            if mode == .large {
                self.largeFiles = found.sorted { $0.size > $1.size }
            } else {
                self.progressText = "Comparando \(found.count) arquivos…"
                let groups = await Task.detached(priority: .userInitiated) { () -> [DuplicateGroup] in
                    LargeFilesStore.findDuplicates(found)
                }.value
                self.groups = groups.sorted { $0.wasted > $1.wasted }
                // Já deixa marcadas as cópias, mantendo o original (o mais antigo).
                var sel = Set<String>()
                for g in self.groups { for f in g.files.dropFirst() { sel.insert(f.id) } }
                self.selected = sel
            }
            self.isWorking = false
            self.hasScanned = true
            self.progressText = ""
        }
    }

    nonisolated static func collect(root: URL, minBytes: Int64, protected: [String]) -> [FoundFile] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library").standardizedFileURL.path
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else { return [] }
        var result: [FoundFile] = []
        for case let url as URL in e {
            let path = url.standardizedFileURL.path
            if path == library || protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                e.skipDescendants()
                continue
            }
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            let size = Int64(v.fileSize ?? 0)
            guard size >= minBytes else { continue }
            result.append(FoundFile(id: path, url: url, size: size, modified: v.contentModificationDate ?? Date()))
        }
        return result
    }

    nonisolated static func findDuplicates(_ files: [FoundFile]) -> [DuplicateGroup] {
        var groups: [DuplicateGroup] = []
        let bySize = Dictionary(grouping: files, by: { $0.size }).filter { $0.value.count > 1 }
        for (_, sameSize) in bySize {
            // Primeiro compara um pedaço do começo e do fim; só depois o arquivo inteiro.
            let byQuick = Dictionary(grouping: sameSize, by: { quickHash($0.url) ?? UUID().uuidString }).filter { $0.value.count > 1 }
            for (_, candidates) in byQuick {
                let byFull = Dictionary(grouping: candidates, by: { fullHash($0.url) ?? UUID().uuidString }).filter { $0.value.count > 1 }
                for (hash, same) in byFull {
                    let ordered = same.sorted { $0.modified < $1.modified }
                    groups.append(DuplicateGroup(id: hash, files: ordered))
                }
            }
        }
        return groups
    }

    nonisolated static func quickHash(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunk = 64 * 1024
        if let head = try? handle.read(upToCount: chunk) { hasher.update(data: head) }
        if let end = try? handle.seekToEnd(), end > UInt64(chunk) {
            try? handle.seek(toOffset: end - UInt64(chunk))
            if let tail = try? handle.read(upToCount: chunk) { hasher.update(data: tail) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func fullHash(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data: Data? = autoreleasepool { try? handle.read(upToCount: 4 * 1024 * 1024) }
            guard let d = data, !d.isEmpty else { break }
            hasher.update(data: d)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    func toggle(_ file: FoundFile) {
        if selected.contains(file.id) { selected.remove(file.id) } else { selected.insert(file.id) }
    }

    /// Sempre manda para a Lixeira (dá para recuperar).
    func moveSelectedToTrash(history: HistoryStore, protected: [String]) {
        guard !isWorking else { return }
        let all = largeFiles + groups.flatMap { $0.files }
        var seen = Set<String>()
        let targets = all.filter { selected.contains($0.id) && seen.insert($0.id).inserted }
        guard !targets.isEmpty else { return }
        // Nunca apaga todas as cópias de um grupo: pelo menos uma fica.
        for g in groups where g.files.allSatisfy({ selected.contains($0.id) }) {
            message = "Em um dos grupos todas as cópias estavam marcadas. Desmarque pelo menos uma para manter o original."
            return
        }
        isWorking = true
        progressText = "Movendo \(targets.count) arquivos para a Lixeira…"
        let currentMode = mode
        let folderName = folder.lastPathComponent

        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> (moved: Int64, count: Int, failures: Int, removed: Set<String>) in
                var moved: Int64 = 0
                var count = 0
                var failures = 0
                var removed = Set<String>()
                for f in targets {
                    let path = f.url.standardizedFileURL.path
                    if protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                        failures += 1
                        continue
                    }
                    do {
                        try FileManager.default.trashItem(at: f.url, resultingItemURL: nil)
                        moved += f.size
                        count += 1
                        removed.insert(f.id)
                    } catch {
                        failures += 1
                    }
                }
                return (moved, count, failures, removed)
            }.value

            if outcome.count > 0 {
                history.add(HistoryEntry(
                    date: Date(), kind: .duplicates,
                    title: currentMode == .large ? "Arquivos grandes para a Lixeira" : "Duplicados para a Lixeira",
                    detail: "\(outcome.count) arquivos em \(folderName)",
                    bytes: outcome.moved
                ))
            }
            message = "\(outcome.count) arquivos (\(formatBytes(outcome.moved))) foram para a Lixeira." + (outcome.failures > 0 ? " \(outcome.failures) não puderam ser movidos." : "")
            largeFiles.removeAll { outcome.removed.contains($0.id) }
            groups = groups.compactMap { g in
                let remaining = g.files.filter { !outcome.removed.contains($0.id) }
                return remaining.count > 1 ? DuplicateGroup(id: g.id, files: remaining) : nil
            }
            selected.subtract(outcome.removed)
            isWorking = false
            progressText = ""
        }
    }
}
