import SwiftUI
import AppKit
import CryptoKit
import UserNotifications

// MARK: - Caçador de cópias entre HDs

struct DupeFile: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let modified: Date
    let volumeName: String
    let isExternal: Bool
}

struct DupeGroup: Identifiable, Hashable {
    let id = UUID()
    let files: [DupeFile]
    let similar: Bool   // true = fotos parecidas; false = cópias idênticas
    var size: Int64 { files.first?.size ?? 0 }
    var acrossDisks: Bool { Set(files.map(\.volumeName)).count > 1 }
}

@MainActor
final class CrossDupesStore: ObservableObject {
    @Published var chosenVolumes: Set<String> = []
    @Published var minSizeMB: Double = 5
    @Published var includeSimilar = true
    @Published private(set) var isScanning = false
    @Published private(set) var status = ""
    @Published private(set) var groups: [DupeGroup] = []
    @Published var toDelete: Set<String> = []
    @Published var message: String?
    @Published private(set) var lastScan: Date?

    var reclaimable: Int64 {
        groups.flatMap(\.files).filter { toDelete.contains($0.id) }.reduce(0) { $0 + $1.size }
    }

    func scan(volumes: [VolumeInfo], protected: [String] = []) {
        guard !isScanning else { return }
        let vols = volumes.filter { chosenVolumes.isEmpty || chosenVolumes.contains($0.id) }
        guard !vols.isEmpty else { return }
        isScanning = true
        groups = []
        toDelete = []
        message = nil
        status = "Listando arquivos…"
        let minSize = Int64(minSizeMB * 1_048_576)
        let similar = includeSimilar
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            let home = fm.homeDirectoryForCurrentUser
            var all: [DupeFile] = []
            for v in vols {
                let root = v.isRoot ? home : v.url
                guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey, .isPackageKey],
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else { continue }
                for case let url as URL in e {
                    let p = url.path
                    let stdPath = url.standardizedFileURL.path
                    if protected.contains(where: { stdPath == $0 || stdPath.hasPrefix($0 + "/") }) { e.skipDescendants(); continue }
                    if v.isRoot && (p.hasPrefix(home.path + "/Library") || p.contains(".photoslibrary")) { e.skipDescendants(); continue }
                    if p.contains("/.Trashes") || p.contains("/.Spotlight") || p.contains("/.fseventsd") { e.skipDescendants(); continue }
                    guard let r = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey]),
                          r.isRegularFile == true else { continue }
                    let size = Int64(r.fileSize ?? 0)
                    guard size >= minSize else { continue }
                    all.append(DupeFile(url: url, size: size, modified: r.contentModificationDate ?? Date(), volumeName: v.name, isExternal: !v.isRoot))
                    if all.count % 2000 == 0 {
                        let n = all.count
                        await MainActor.run { self.status = "Listando arquivos… \(n)" }
                    }
                }
            }
            // 1) mesmo tamanho  2) mesma "impressão digital" (5 pedaços do arquivo)
            await MainActor.run { self.status = "Comparando \(all.count) arquivos…" }
            var bySize: [Int64: [DupeFile]] = [:]
            for f in all { bySize[f.size, default: []].append(f) }
            var exact: [DupeGroup] = []
            var inExact = Set<String>()
            for (_, same) in bySize where same.count > 1 {
                var byPrint: [String: [DupeFile]] = [:]
                for f in same { if let fp = CrossDupesStore.fingerprint(f.url, size: f.size) { byPrint[fp, default: []].append(f) } }
                for (_, g) in byPrint where g.count > 1 {
                    exact.append(DupeGroup(files: g, similar: false))
                    g.forEach { inExact.insert($0.id) }
                }
            }
            // 3) fotos parecidas (IA de imagem: dHash paralelo + Multi-Index Hashing)
            var similarGroups: [DupeGroup] = []
            if similar {
                await MainActor.run { self.status = "Procurando fotos parecidas…" }
                let images = Array(all.filter { ContentAI.imageExts.contains($0.url.pathExtension.lowercased()) && !inExact.contains($0.id) }.prefix(15_000))
                if images.count > 1 {
                    let workers = max(1, min(ProcessInfo.processInfo.activeProcessorCount, 8))
                    let chunkSize = max(1, (images.count + workers - 1) / workers)
                    let lock = NSLock()
                    var hashes: [(DupeFile, UInt64)] = []
                    hashes.reserveCapacity(images.count)

                    DispatchQueue.concurrentPerform(iterations: workers) { worker in
                        let start = worker * chunkSize
                        let end = min(images.count, start + chunkSize)
                        guard start < end else { return }
                        var local: [(DupeFile, UInt64)] = []
                        local.reserveCapacity(end - start)
                        for idx in start..<end {
                            let f = images[idx]
                            autoreleasepool {
                                guard let src = CGImageSourceCreateWithURL(f.url as CFURL, nil),
                                      let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary),
                                      let h = SimilarMediaStore.dHash(cg) else { return }
                                local.append((f, h))
                            }
                        }
                        lock.lock()
                        hashes.append(contentsOf: local)
                        lock.unlock()
                    }

                    let clusters = SimilarMediaStore.clusterByHash(items: hashes, threshold: 4)
                    similarGroups = clusters.map { DupeGroup(files: $0, similar: true) }
                }
            }
            let result = (exact.sorted { $0.size * Int64($0.files.count) > $1.size * Int64($1.files.count) }) + similarGroups
            await MainActor.run {
                self.groups = result
                self.toDelete = Set(result.flatMap { g in CrossDupesStore.suggestedDeletes(g) })
                self.isScanning = false
                self.lastScan = Date()
                self.status = result.isEmpty ? "Nenhuma cópia encontrada." : "\(result.count) grupos encontrados."
                SoundFX.shared.play(result.isEmpty ? .success : .found)
                HUDCenter.shared.show("Caçador de cópias", result.isEmpty ? "Nenhuma cópia nos discos." : "Achei \(result.count) grupos de cópias. Revise o que apagar.", symbol: "doc.on.doc.fill", notifySystem: false)
                SystemNotifier.shared.post(
                    title: "Caçador de cópias terminou",
                    body: result.isEmpty ? "Nenhuma cópia encontrada." : "\(result.count) grupos de cópias para você revisar.",
                    section: .large
                )
            }
        }
    }

    /// Sugestão: manter a cópia do HD externo (libera o Mac); se todas no mesmo lugar, manter a mais antiga.
    nonisolated static func suggestedDeletes(_ g: DupeGroup) -> [String] {
        let keep: DupeFile
        if let ext = g.files.filter({ $0.isExternal }).min(by: { $0.modified < $1.modified }) {
            keep = ext
        } else {
            keep = g.files.min { $0.modified < $1.modified } ?? g.files[0]
        }
        return g.files.filter { $0.id != keep.id }.map(\.id)
    }

    nonisolated static func fingerprint(_ url: URL, size: Int64) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        let chunk = 65_536
        for frac in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let off = max(0, min(size - Int64(chunk), Int64(Double(size) * frac)))
            try? h.seek(toOffset: UInt64(off))
            if let d = try? h.read(upToCount: chunk) { hasher.update(data: d) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Comparação completa, byte a byte, antes de apagar uma cópia "idêntica".
    nonisolated static func identical(_ a: URL, _ b: URL) -> Bool {
        guard let ha = try? FileHandle(forReadingFrom: a), let hb = try? FileHandle(forReadingFrom: b) else { return false }
        defer { try? ha.close(); try? hb.close() }
        while true {
            let da = (try? ha.read(upToCount: 4_194_304)) ?? Data()
            let db = (try? hb.read(upToCount: 4_194_304)) ?? Data()
            if da != db { return false }
            if da.isEmpty { return true }
        }
    }

    func toggle(_ f: DupeFile) {
        if toDelete.contains(f.id) { toDelete.remove(f.id) } else { toDelete.insert(f.id) }
    }

    func deleteSelected(history: HistoryStore, protected: [String] = []) {
        for g in groups where g.files.allSatisfy({ toDelete.contains($0.id) }) {
            message = "Num grupo todas as cópias estavam marcadas. Deixe pelo menos uma."
            SoundFX.shared.play(.error)
            return
        }
        let plan = groups.map { g in (g, g.files.filter { toDelete.contains($0.id) }, g.files.first { !toDelete.contains($0.id) }) }
        status = "Conferindo e apagando…"
        isScanning = true
        Task.detached(priority: .userInitiated) {
            var freed: Int64 = 0
            var count = 0
            var skipped = 0
            var actuallyRemoved = Set<String>()
            for (g, deletes, keep) in plan {
                guard let keep else { continue }
                for f in deletes {
                    let stdPath = f.url.standardizedFileURL.path
                    if protected.contains(where: { stdPath == $0 || stdPath.hasPrefix($0 + "/") }) { skipped += 1; continue }
                    // Cópia idêntica: confere byte a byte com a que fica.
                    if !g.similar && !CrossDupesStore.identical(f.url, keep.url) { skipped += 1; continue }
                    do {
                        try FileManager.default.trashItem(at: f.url, resultingItemURL: nil)
                        freed += f.size
                        count += 1
                        actuallyRemoved.insert(f.id)
                    } catch { skipped += 1 }
                }
            }
            let fr = freed, c = count, sk = skipped, removed = actuallyRemoved
            await MainActor.run {
                self.isScanning = false
                if c > 0 {
                    history.add(HistoryEntry(date: Date(), kind: .duplicates, title: "Duplicados entre discos para a Lixeira", detail: "\(c) arquivos", bytes: fr))
                }
                self.message = "\(c) cópias foram para a Lixeira (\(formatBytes(fr)))." + (sk > 0 ? " \(sk) foram mantidas porque não eram 100% iguais, estavam protegidas ou em uso." : "")
                SoundFX.shared.play(.zap)
                self.groups = self.groups.compactMap { g in
                    let rest = g.files.filter { !removed.contains($0.id) }
                    return rest.count > 1 ? DupeGroup(files: rest, similar: g.similar) : nil
                }
                self.toDelete.subtract(removed)
                self.status = ""
            }
        }
    }
}

struct CrossDupesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: CrossDupesStore
    @EnvironmentObject var history: HistoryStore
    @State private var confirm = false

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    ScreenHeader(theme: theme, title: "Cópias entre HDs", subtitle: "Arquivos iguais ou parecidos espalhados nos seus discos", symbol: "square.on.square.dashed")
                    HelpButton(theme: theme, text: "Ele lê o Mac e todos os HDs/SSDs conectados, em segundo plano (você pode usar outras telas). Acha arquivos IDÊNTICOS (mesmo conteúdo) e FOTOS PARECIDAS. Já sugere qual manter: a cópia que está no HD externo (assim libera o Mac) ou a mais antiga. Você confere e desmarca o que quiser. Antes de apagar uma cópia idêntica, ele compara byte a byte com a que fica. Tudo vai para a Lixeira de cada disco.")
                }
                // Discos
                HStack(spacing: 10) {
                    ForEach(app.volumes) { v in
                        let on = store.chosenVolumes.isEmpty || store.chosenVolumes.contains(v.id)
                        Button {
                            if store.chosenVolumes.isEmpty { store.chosenVolumes = Set(app.volumes.map(\.id)) }
                            if on { store.chosenVolumes.remove(v.id) } else { store.chosenVolumes.insert(v.id) }
                        } label: {
                            Label(v.name, systemImage: on ? "checkmark.circle.fill" : "circle")
                                .font(.mono(11, .bold))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundColor(on ? theme.background : theme.text)
                                .background(Capsule().fill(on ? theme.primary : theme.panel))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                HStack(spacing: 16) {
                    Text("Maiores que").font(.mono(11)).foregroundColor(theme.dim)
                    Picker("", selection: $store.minSizeMB) {
                        Text("1 MB").tag(1.0); Text("5 MB").tag(5.0); Text("20 MB").tag(20.0); Text("100 MB").tag(100.0)
                    }
                    .pickerStyle(.segmented).frame(width: 260)
                    Toggle("Fotos parecidas", isOn: $store.includeSimilar).toggleStyle(.switch).font(.mono(11))
                    Spacer()
                    Button { store.scan(volumes: app.volumes, protected: app.protectedFolders) } label: { Label(store.isScanning ? "Caçando…" : "Caçar cópias", systemImage: "scope") }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                        .disabled(store.isScanning)
                }
                if store.isScanning || !store.status.isEmpty {
                    HStack(spacing: 10) {
                        if store.isScanning { ProgressView().controlSize(.small) }
                        Text(store.status).font(.mono(11)).foregroundColor(theme.primary)
                    }
                }
                if !store.groups.isEmpty {
                    HStack {
                        ArcadeNumber(bytes: store.reclaimable, color: theme.primary, height: 24)
                        Text("marcados para liberar").font(.mono(10)).foregroundColor(theme.dim)
                        Spacer()
                        Button { confirm = true } label: { Label("Apagar marcados", systemImage: "trash.fill") }
                            .buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true))
                            .disabled(store.toDelete.isEmpty || store.isScanning)
                    }
                }
                if let m = store.message { Text(m).font(.mono(11, .bold)).foregroundColor(theme.primary) }
                ForEach(store.groups) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: g.similar ? "photo.on.rectangle.angled" : "equal.square.fill").foregroundColor(g.similar ? theme.accent : theme.primary)
                            Text(g.similar ? "PARECIDAS" : "IDÊNTICAS").font(.mono(10, .black)).foregroundColor(g.similar ? theme.accent : theme.primary)
                            if g.acrossDisks { Text("EM DISCOS DIFERENTES").font(.mono(9, .black)).foregroundColor(theme.background).padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.secondary)) }
                            Spacer()
                            Text("\(g.files.count) × \(formatBytes(g.size))").font(.mono(10)).foregroundColor(theme.dim)
                        }
                        ForEach(g.files) { f in
                            let del = store.toDelete.contains(f.id)
                            HStack(spacing: 10) {
                                FileThumb(url: f.url, size: 60).frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.url.lastPathComponent).font(.mono(11, .bold)).foregroundColor(theme.text).lineLimit(1)
                                    Text((f.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath).font(.mono(9)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Label(f.volumeName, systemImage: f.isExternal ? "externaldrive.fill" : "internaldrive.fill").font(.mono(9, .bold)).foregroundColor(theme.dim)
                                Text(formatDate(f.modified)).font(.mono(9)).foregroundColor(theme.dim)
                                Button { store.toggle(f) } label: {
                                    Text(del ? "APAGAR" : "MANTER").font(.mono(9, .black))
                                        .frame(width: 64).padding(.vertical, 5)
                                        .foregroundColor(theme.background)
                                        .background(Capsule().fill(del ? theme.danger : theme.primary))
                                }
                                .buttonStyle(.plain)
                                Button { NSWorkspace.shared.activateFileViewerSelecting([f.url]) } label: { Image(systemName: "magnifyingglass") }
                                    .buttonStyle(.plain).foregroundColor(theme.dim)
                            }
                        }
                    }
                    .padding(12)
                    .neonPanel(theme, glow: false)
                }
            }
            .padding(26)
        }
        .alert("Apagar as cópias marcadas?", isPresented: $confirm) {
            Button("Mandar \(formatBytes(store.reclaimable)) para a Lixeira", role: .destructive) { store.deleteSelected(history: history, protected: app.protectedFolders) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Cada cópia idêntica é conferida byte a byte com a que fica antes de sair. Elas vão para a Lixeira do disco onde estão.")
        }
    }
}

// MARK: - Avisos estilo HUD

struct HUDMessage: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let text: String
    let symbol: String
    var actionTitle: String?
    var action: (() -> Void)?
    static func == (a: HUDMessage, b: HUDMessage) -> Bool { a.id == b.id }
}

@MainActor
final class HUDCenter: ObservableObject {
    static let shared = HUDCenter()
    @Published var messages: [HUDMessage] = []

    func show(_ title: String, _ text: String, symbol: String = "bolt.fill", actionTitle: String? = nil, notifySystem: Bool = true, section: AppSection? = nil, action: (() -> Void)? = nil) {
        let m = HUDMessage(title: title, text: text, symbol: symbol, actionTitle: actionTitle, action: action)
        messages.append(m)
        if messages.count > 3 { messages.removeFirst() }
        SoundFX.shared.play(.bootLine)
        if notifySystem && !NSApp.isActive {
            SystemNotifier.shared.post(title: "TurboClean: \(title)", body: text, section: section)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 6 : 15)) { [weak self] in
            self?.messages.removeAll { $0.id == m.id }
        }
    }

    func dismiss(_ m: HUDMessage) { messages.removeAll { $0.id == m.id } }
}

struct HUDOverlay: View {
    let theme: Theme
    @ObservedObject var hud = HUDCenter.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            ForEach(hud.messages) { m in
                HStack(alignment: .top, spacing: 10) {
                    RobotSprite(theme: theme, mood: m.action == nil ? .happy : .worried, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: m.symbol).foregroundColor(theme.secondary)
                            Text(m.title.uppercased()).font(.mono(10, .black)).foregroundColor(theme.secondary)
                        }
                        Text(m.text).font(.mono(11)).foregroundColor(theme.text).fixedSize(horizontal: false, vertical: true)
                        if let t = m.actionTitle, let a = m.action {
                            HStack {
                                Button(t) { a(); hud.dismiss(m) }.buttonStyle(NeonButtonStyle(color: theme.danger, prominent: true))
                                Button("Agora não") { hud.dismiss(m) }.buttonStyle(NeonButtonStyle(color: theme.dim))
                            }
                        }
                    }
                    Button { hud.dismiss(m) } label: { Image(systemName: "xmark").font(.system(size: 9)) }.buttonStyle(.plain).foregroundColor(theme.dim)
                }
                .padding(12)
                .frame(width: 330, alignment: .leading)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 4).fill(theme.panel.opacity(0.96))
                        // Cantos de HUD
                        HUDCorners().stroke(theme.primary, lineWidth: 2)
                    }
                )
                .shadow(color: theme.primary.opacity(0.4), radius: 10)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.top, 18)
        .padding(.trailing, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: hud.messages)
    }
}

struct HUDCorners: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l: CGFloat = 14
        for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
            p.move(to: CGPoint(x: x + l * dx, y: y))
            p.addLine(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x, y: y + l * dy))
        }
        return p
    }
}
