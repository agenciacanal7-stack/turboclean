import SwiftUI
import AppKit
import IOKit.pwr_mgt

// MARK: - Mac acordado (assertion de energia)

@MainActor
final class KeepAwake: ObservableObject {
    static let shared = KeepAwake()
    @Published private(set) var isOn = false
    private var assertion: IOPMAssertionID = 0
    private var reasons = 0

    func set(_ on: Bool) {
        if on && !isOn {
            var id: IOPMAssertionID = 0
            let r = IOPMAssertionCreateWithName(kIOPMAssertionTypeNoIdleSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "TurboClean: Mac acordado" as CFString, &id)
            if r == kIOReturnSuccess { assertion = id; isOn = true }
        } else if !on && isOn {
            IOPMAssertionRelease(assertion)
            isOn = false
        }
    }

    func toggle() { set(!isOn) }
}

// MARK: - Mudança para o HD

struct MoveItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    var size: Int64?
    var isFolder: Bool
}

@MainActor
final class MoveStore: ObservableObject {
    @Published var items: [MoveItem] = []
    @Published var destinationID: String?
    @Published var deleteAfterVerify = true
    @Published private(set) var isMoving = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var copied: Int64 = 0
    @Published private(set) var currentName = ""
    @Published var message: String?
    @Published var errorMessage: String?

    var total: Int64 { items.compactMap(\.size).reduce(0, +) }

    /// Só pastas/arquivos do usuário (ou de outro disco). Nunca a Biblioteca, nunca as pastas principais em si.
    func validate(_ url: URL) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        let blocked = ["", "/Desktop", "/Documents", "/Downloads", "/Pictures", "/Movies", "/Music", "/Library", "/Applications", "/Public"].map { home + $0 }
        if blocked.contains(path) { return "Não dá para mover a pasta principal “\(url.lastPathComponent)” inteira. Mova as pastas que estão dentro dela." }
        if path.hasPrefix(home + "/Library/") || path.hasPrefix(home + "/.") { return "Arquivos da Biblioteca do sistema não podem ser movidos." }
        if url.pathExtension.lowercased() == "photoslibrary" { return "A Fototeca do Fotos deve ser movida pelo próprio app Fotos." }
        guard path.hasPrefix(home + "/") || path.hasPrefix("/Volumes/") else { return "Só dá para mover arquivos da sua pasta de usuário ou de outros discos." }
        if items.contains(where: { path.hasPrefix($0.url.path + "/") || $0.url.path == path }) { return "Esse item já está na lista." }
        return nil
    }

    func add(_ urls: [URL]) {
        for url in urls {
            if let problem = validate(url) { errorMessage = problem; continue }
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            items.append(MoveItem(url: url, size: nil, isFolder: isDir.boolValue))
            let u = url
            Task.detached(priority: .utility) {
                let size = MoveStore.measure(u).bytes
                await MainActor.run {
                    if let i = self.items.firstIndex(where: { $0.url == u }) { self.items[i].size = size }
                }
            }
        }
    }

    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = true
        p.allowsMultipleSelection = true
        p.prompt = "Escolher"
        if p.runModal() == .OK { add(p.urls) }
    }

    nonisolated static func measure(_ url: URL) -> (bytes: Int64, files: Int) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return (0, 0) }
        if !isDir.boolValue {
            let s = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return (Int64(s), 1)
        }
        var bytes: Int64 = 0
        var files = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in e {
                guard let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
                bytes += Int64(v.fileSize ?? 0)
                files += 1
            }
        }
        return (bytes, files)
    }

    func start(volume: VolumeInfo?, history: HistoryStore) {
        guard let volume, !items.isEmpty, !isMoving else { return }
        let need = total
        if need > volume.free {
            errorMessage = "Não cabe: precisa de \(formatBytes(need)) e o \(volume.name) tem \(formatBytes(volume.free)) livres."
            return
        }
        errorMessage = nil
        message = nil
        isMoving = true
        progress = 0
        copied = 0
        KeepAwake.shared.set(true)
        SoundFX.shared.play(.whoosh)
        let base = volume.url.appendingPathComponent("TurboClean Mudança", isDirectory: true)
        let list = items
        let deleteOriginal = deleteAfterVerify
        let totalBytes = max(1, need)
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try? fm.createDirectory(at: base, withIntermediateDirectories: true)
            var records: [MoveRecord] = []
            var failures: [String] = []
            var done: Int64 = 0
            var moved: Int64 = 0
            for item in list {
                let src = item.url
                var dst = base.appendingPathComponent(src.lastPathComponent)
                var n = 2
                while fm.fileExists(atPath: dst.path) {
                    dst = base.appendingPathComponent("\(src.deletingPathExtension().lastPathComponent) (\(n))" + (src.pathExtension.isEmpty ? "" : ".\(src.pathExtension)"))
                    n += 1
                }
                await MainActor.run { self.currentName = src.lastPathComponent }
                let before = MoveStore.measure(src)
                let ok = MoveStore.copyTree(from: src, to: dst) { bytes in
                    done += bytes
                    let p = min(1, Double(done) / Double(totalBytes))
                    let d = done
                    Task { @MainActor in self.progress = p; self.copied = d }
                }
                // Confere: mesma quantidade de arquivos e mesmo tamanho.
                let after = MoveStore.measure(dst)
                guard ok, after.files == before.files, after.bytes == before.bytes else {
                    failures.append(src.lastPathComponent)
                    continue
                }
                if deleteOriginal {
                    do { try fm.removeItem(at: src) } catch { failures.append(src.lastPathComponent + " (cópia feita, original ficou)") ; continue }
                } else {
                    do { try fm.trashItem(at: src, resultingItemURL: nil) } catch { failures.append(src.lastPathComponent + " (cópia feita, original ficou)"); continue }
                }
                records.append(MoveRecord(from: src.path, to: dst.path))
                moved += before.bytes
            }
            let recs = records, fails = failures, total = moved
            await MainActor.run {
                self.isMoving = false
                KeepAwake.shared.set(false)
                if !recs.isEmpty {
                    var entry = HistoryEntry(date: Date(), kind: .organize, title: "Mudança para o HD: \(recs.count) itens", detail: base.path, bytes: total)
                    entry.moves = recs
                    history.add(entry)
                }
                self.items.removeAll { item in recs.contains { $0.from == item.url.path } }
                if fails.isEmpty {
                    self.message = "Mudança feita! \(formatBytes(total)) foram para o HD e saíram do Mac. Dá para desfazer no Histórico."
                    SoundFX.shared.play(.success)
                    MascotVoice.shared.say("Mudança concluída. Liberei \(formatBytes(total)) no seu Mac.")
                } else {
                    self.errorMessage = "Alguns itens não foram movidos: \(fails.joined(separator: ", ")). Os originais continuam no Mac."
                    SoundFX.shared.play(.error)
                }
            }
        }
    }

    /// Copia arquivo ou pasta inteira, avisando os bytes copiados.
    nonisolated static func copyTree(from src: URL, to dst: URL, onBytes: (Int64) -> Void) -> Bool {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: src.path, isDirectory: &isDir) else { return false }
        if !isDir.boolValue {
            do {
                try fm.copyItem(at: src, to: dst)
                onBytes(Int64((try? src.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0))
                return true
            } catch { return false }
        }
        do { try fm.createDirectory(at: dst, withIntermediateDirectories: true) } catch { return false }
        guard let e = fm.enumerator(at: src, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey], options: [], errorHandler: { _, _ in true }) else { return false }
        let base = src.standardizedFileURL.path
        for case let f as URL in e {
            let rel = String(f.standardizedFileURL.path.dropFirst(base.count + 1))
            let target = dst.appendingPathComponent(rel)
            guard let v = try? f.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]) else { return false }
            do {
                if v.isSymbolicLink == true {
                    try fm.copyItem(at: f, to: target)
                } else if v.isDirectory == true {
                    try fm.createDirectory(at: target, withIntermediateDirectories: true)
                } else {
                    try fm.copyItem(at: f, to: target)
                    onBytes(Int64(v.fileSize ?? 0))
                }
            } catch {
                return false
            }
        }
        return true
    }
}

struct MoveToDriveView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: MoveStore
    @EnvironmentObject var history: HistoryStore
    @State private var dropHover = false
    @State private var confirm = false

    private var externals: [VolumeInfo] { app.volumes.filter { !$0.isRoot } }
    private var destination: VolumeInfo? { externals.first { $0.id == store.destinationID } ?? externals.first }

    var body: some View {
        let theme = app.theme
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        ScreenHeader(theme: theme, title: "Mudança para o HD", subtitle: "Leve pastas inteiras do Mac para o SSD/HD e libere espaço", symbol: "shippingbox.and.arrow.backward.fill")
                        HelpButton(theme: theme, text: "Escolha pastas ou arquivos e um HD/SSD externo. O TurboClean copia tudo para a pasta “TurboClean Mudança” no HD, CONFERE (mesma quantidade de arquivos e mesmo tamanho) e só então tira do Mac. Se algo não bater, o original fica onde estava. Tudo pode ser desfeito no Histórico (volta para o mesmo lugar). O Mac fica acordado durante a mudança.")
                    }

                    // Origem
                    VStack(spacing: 10) {
                        Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 34, weight: .bold)).foregroundColor(dropHover ? theme.secondary : theme.primary)
                        Text("Arraste pastas ou arquivos aqui").font(.mono(13, .bold)).foregroundColor(theme.text)
                        Button("Escolher…") { store.choose() }.buttonStyle(NeonButtonStyle(color: theme.primary))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                    .background(RoundedRectangle(cornerRadius: 14).stroke(dropHover ? theme.secondary : theme.primary.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [7, 5])))
                    .onDrop(of: [.fileURL], isTargeted: $dropHover) { providers in
                        for p in providers {
                            _ = p.loadObject(ofClass: URL.self) { url, _ in
                                if let url { Task { @MainActor in store.add([url]) } }
                            }
                        }
                        return true
                    }

                    if !store.items.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(store.items) { item in
                                HStack(spacing: 10) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 26, height: 26)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.url.lastPathComponent).font(.mono(12, .bold)).foregroundColor(theme.text).lineLimit(1)
                                        Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath).font(.mono(9)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(item.size.map { formatBytes($0) } ?? "medindo…").font(.mono(11, .bold)).foregroundColor(theme.text)
                                    Button { store.items.removeAll { $0.id == item.id } } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).foregroundColor(theme.dim).disabled(store.isMoving)
                                }
                                .padding(8)
                                .neonPanel(theme, glow: false)
                            }
                        }
                    }

                    // Destino
                    Label("PARA ONDE", systemImage: "externaldrive.fill").font(.mono(11, .black)).foregroundColor(theme.secondary)
                    if externals.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "cable.connector").foregroundColor(theme.danger)
                            Text("Conecte um HD ou SSD externo para fazer a mudança.").font(.mono(11)).foregroundColor(theme.text)
                            Button("Atualizar") { app.refreshVolumes() }.buttonStyle(NeonButtonStyle(color: theme.primary))
                        }
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(externals) { v in
                                    let sel = destination?.id == v.id
                                    Button { store.destinationID = v.id; SoundFX.shared.play(.toggle) } label: {
                                        HStack(spacing: 10) {
                                            LiquidTank(fraction: 1 - v.freeFraction, color: theme.primary, background: theme.background, animated: sel).frame(width: 26, height: 56)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(v.name).font(.mono(12, .black)).foregroundColor(theme.text)
                                                Text("\(formatBytes(v.free)) livres").font(.mono(10)).foregroundColor(theme.dim)
                                            }
                                        }
                                        .padding(12)
                                        .neonPanel(theme, color: sel ? theme.secondary : nil, glow: sel)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Toggle(isOn: $store.deleteAfterVerify) {
                        Label("Depois de conferir, tirar do Mac na hora (libera o espaço já)", systemImage: "bolt.fill").font(.mono(11)).foregroundColor(theme.text)
                    }
                    .toggleStyle(.switch)
                    Text(store.deleteAfterVerify ? "Ligado: depois da conferência, o original sai do Mac na hora." : "Desligado: depois da conferência, o original vai para a Lixeira.")
                        .font(.mono(9)).foregroundColor(theme.dim)

                    HStack {
                        ArcadeNumber(bytes: store.total, color: theme.primary, height: 22)
                        Text("para mover").font(.mono(10)).foregroundColor(theme.dim)
                        Spacer()
                        Button { confirm = true } label: { Label("FAZER A MUDANÇA", systemImage: "shippingbox.fill") }
                            .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                            .disabled(store.items.isEmpty || destination == nil || store.isMoving || store.items.contains { $0.size == nil })
                    }
                    if let m = store.message { Text(m).font(.mono(11, .bold)).foregroundColor(theme.primary) }
                    if let e = store.errorMessage { Text(e).font(.mono(11)).foregroundColor(theme.danger) }
                }
                .padding(26)
            }
            if store.isMoving {
                MovingAnimation(theme: theme, progress: store.progress, copied: store.copied, total: store.total, name: store.currentName, destination: destination?.name ?? "HD")
                    .transition(.opacity)
            }
        }
        .alert("Fazer a mudança?", isPresented: $confirm) {
            Button("Mover \(formatBytes(store.total))") { store.start(volume: destination, history: history) }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("\(store.items.count) itens vão para \(destination?.name ?? "o HD") e, depois de conferidos, saem do Mac. Dá para desfazer no Histórico.")
        }
    }
}

/// O robô levando caixas do Mac até o HD.
struct MovingAnimation: View {
    let theme: Theme
    let progress: Double
    let copied: Int64
    let total: Int64
    let name: String
    let destination: String

    var body: some View {
        ZStack {
            theme.background.opacity(0.93).ignoresSafeArea()
            VStack(spacing: 22) {
                GlitchText(text: "MUDANÇA EM ANDAMENTO", font: .mono(22, .black), color: theme.text, theme: theme, intensity: 0.8)
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let phase = (t * 0.45).truncatingRemainder(dividingBy: 1)
                    let goingRight = phase < 0.5
                    let x = goingRight ? phase * 2 : (1 - phase) * 2
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .leading) {
                            Rectangle().fill(theme.primary.opacity(0.3)).frame(height: 2).offset(y: 46)
                            Image(systemName: "desktopcomputer").font(.system(size: 54, weight: .bold)).foregroundColor(theme.primary).neonGlow(theme.primary, radius: 8)
                            Image(systemName: "externaldrive.fill").font(.system(size: 54, weight: .bold)).foregroundColor(theme.secondary).neonGlow(theme.secondary, radius: 8)
                                .offset(x: w - 64)
                            VStack(spacing: -4) {
                                if goingRight {
                                    Image(systemName: "shippingbox.fill").font(.system(size: 22)).foregroundColor(.orange)
                                        .offset(y: CGFloat(sin(t * 12)) * 2)
                                }
                                RobotSprite(theme: theme, mood: goingRight ? .happy : .idle, size: 56)
                            }
                            .scaleEffect(x: goingRight ? 1 : -1, y: 1)
                            .offset(x: 70 + CGFloat(x) * (w - 200), y: -6)
                        }
                    }
                    .frame(width: 520, height: 90)
                }
                Text(name).font(.mono(12)).foregroundColor(theme.dim).lineLimit(1).truncationMode(.middle).frame(width: 480)
                NeonProgressBar(theme: theme, value: progress).frame(width: 480)
                Text("\(formatBytes(copied)) de \(formatBytes(total)) → \(destination)").font(.mono(13, .bold)).foregroundColor(theme.primary)
                Text("Não desconecte o HD. O Mac fica acordado até terminar.").font(.mono(10)).foregroundColor(theme.dim)
            }
        }
    }
}
