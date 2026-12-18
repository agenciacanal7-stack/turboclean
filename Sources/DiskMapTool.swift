import SwiftUI
import AppKit

struct MapEntry: Identifiable, Hashable {
    let id: String
    let url: URL
    let name: String
    let size: Int64
    let isFolder: Bool
}

@MainActor
final class DiskMapStore: ObservableObject {
    @Published private(set) var current: URL = FileManager.default.homeDirectoryForCurrentUser
    @Published private(set) var entries: [MapEntry] = []
    @Published private(set) var isLoading = false
    @Published private(set) var progress = ""
    @Published var hovered: String?
    @Published var message: String?
    private var cache: [String: [MapEntry]] = [:]
    private var loadToken = UUID()

    var total: Int64 { entries.reduce(0) { $0 + $1.size } }

    var breadcrumb: [URL] {
        var list: [URL] = []
        var u = current
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        while true {
            list.insert(u, at: 0)
            if u.path == "/" || u.standardizedFileURL.path == home { break }
            u = u.deletingLastPathComponent()
        }
        return list
    }

    func open(_ url: URL, force: Bool = false) {
        current = url
        if !force, let cached = cache[url.path] {
            entries = cached
            return
        }
        isLoading = true
        entries = []
        let token = UUID()
        loadToken = token
        Task {
            let fm = FileManager.default
            let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey], options: [])) ?? []
            var results: [MapEntry] = []
            await withTaskGroup(of: MapEntry?.self) { group in
                for child in children {
                    group.addTask(priority: .userInitiated) {
                        let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
                        if v?.isSymbolicLink == true { return nil }
                        let size = DiskScanner.allocatedSize(of: child)
                        guard size > 0 else { return nil }
                        let folder = v?.isDirectory == true && v?.isPackage != true
                        return MapEntry(id: child.path, url: child, name: child.lastPathComponent, size: size, isFolder: folder)
                    }
                }
                var done = 0
                for await entry in group {
                    done += 1
                    if let entry = entry { results.append(entry) }
                    if done % 4 == 0 {
                        let snapshot = results.sorted { $0.size > $1.size }
                        await MainActor.run {
                            guard self.loadToken == token else { return }
                            self.progress = "Medindo \(done) de \(children.count)…"
                            self.entries = snapshot
                        }
                    }
                }
            }
            guard self.loadToken == token else { return }
            let sorted = results.sorted { $0.size > $1.size }
            self.cache[url.path] = sorted
            self.entries = sorted
            self.isLoading = false
            self.progress = ""
        }
    }

    func goUp() {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        guard current.path != "/" else { return }
        if current.standardizedFileURL.path == home {
            open(URL(fileURLWithPath: "/"))
        } else {
            open(current.deletingLastPathComponent())
        }
    }

    /// Só deixa mandar para a Lixeira coisas dentro da sua pasta de usuário, fora da Biblioteca.
    func canTrash(_ entry: MapEntry) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = entry.url.standardizedFileURL.path
        guard path.hasPrefix(home + "/") || path.hasPrefix("/Volumes/") else { return false }
        if path.hasPrefix(home + "/Library") { return false }
        let topLevel = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Public", "Applications", "Library"].map { home + "/" + $0 }
        return !topLevel.contains(path)
    }

    func trash(_ entry: MapEntry, history: HistoryStore) {
        guard canTrash(entry) else { return }
        do {
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
            SoundFX.shared.play(.zap)
            history.add(HistoryEntry(date: Date(), kind: .duplicates, title: "Mapa do disco: \(entry.name) para a Lixeira", detail: (entry.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath, bytes: entry.size))
            message = "“\(entry.name)” (\(formatBytes(entry.size))) foi para a Lixeira."
            cache.removeAll()
            open(current, force: true)
        } catch {
            SoundFX.shared.play(.error)
            message = "Não consegui mover “\(entry.name)”: \(error.localizedDescription)"
        }
    }
}

// MARK: - Tela

struct DiskMapView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: DiskMapStore
    @EnvironmentObject var history: HistoryStore
    @State private var toTrash: MapEntry?
    @AppStorage("diskMapCity") private var cityMode = false

    var body: some View {
        let theme = app.theme
        let palette = [theme.primary, theme.secondary, theme.accent, theme.danger, theme.primary.opacity(0.6), theme.secondary.opacity(0.6), theme.accent.opacity(0.6), theme.danger.opacity(0.6)]
        VStack(alignment: .leading, spacing: 14) {
            ScreenHeader(theme: theme, title: "Mapa do Disco", subtitle: "Clique nos anéis para entrar nas pastas e achar o que ocupa espaço", symbol: "chart.pie")

            // Caminho
            HStack(spacing: 6) {
                Button { store.goUp() } label: { Image(systemName: "arrow.up.circle.fill") }
                    .buttonStyle(.borderless).foregroundColor(theme.primary).font(.system(size: 18))
                    .disabled(store.current.path == "/")
                ForEach(store.breadcrumb, id: \.self) { url in
                    Button(url.path == "/" ? "Disco" : url.lastPathComponent) {
                        SoundFX.shared.play(.click)
                        store.open(url)
                    }
                    .buttonStyle(.borderless)
                    .font(.mono(11, .bold))
                    .foregroundColor(url == store.current ? theme.primary : theme.dim)
                    if url != store.breadcrumb.last {
                        Image(systemName: "chevron.right").font(.system(size: 9)).foregroundColor(theme.dim)
                    }
                }
                Spacer()
                Picker("", selection: $cityMode) {
                    Label("Anéis", systemImage: "chart.pie").tag(false)
                    Label(Unlocks.city ? "Cidade 3D" : "Cidade 3D 🔒", systemImage: "building.2.fill").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                .help(Unlocks.city ? "Veja as pastas como prédios: quanto mais alto, mais espaço ocupa." : "Cidade 3D: libera no nível \(Unlocks.cityLevel) (patente Piloto) ou num baú.")
                Menu("Ir para") {
                    Button("Minha pasta") { store.open(FileManager.default.homeDirectoryForCurrentUser) }
                    Button("Disco inteiro") { store.open(URL(fileURLWithPath: "/")) }
                    ForEach(app.volumes.filter { !$0.isRoot }) { v in
                        Button(v.name) { store.open(v.url) }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Button { store.open(store.current, force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).foregroundColor(theme.dim)
            }

            if let msg = store.message {
                Text(msg).font(.mono(11)).foregroundColor(theme.primary)
            }

            HStack(alignment: .top, spacing: 20) {
                if cityMode && Unlocks.city {
                    City3DView(theme: theme, entries: store.entries) { entry in
                        if entry.isFolder { store.open(entry.url) }
                    }
                    .frame(minWidth: 300, idealWidth: 460, maxWidth: 560, minHeight: 300, maxHeight: 460)
                    .vintagePanel(theme, color: theme.primary)
                    .overlay(alignment: .bottomLeading) {
                        Text("Clique num prédio para entrar · arraste para girar")
                            .font(.mono(9)).foregroundColor(theme.dim).padding(8)
                    }
                } else {
                // Anel
                ZStack {
                    SunburstRing(entries: Array(store.entries.prefix(24)), total: store.total, palette: palette, hovered: store.hovered) { entry in
                        if entry.isFolder {
                            SoundFX.shared.play(.whoosh)
                            store.open(entry.url)
                        }
                    } onHover: { store.hovered = $0 }
                    VStack(spacing: 4) {
                        if let h = store.entries.first(where: { $0.id == store.hovered }) {
                            Text(h.name).font(.mono(12, .bold)).foregroundColor(theme.text).lineLimit(2).multilineTextAlignment(.center)
                            Text(formatBytes(h.size)).font(.mono(20, .black)).foregroundColor(theme.primary)
                        } else {
                            Text(store.current.path == "/" ? "Disco" : store.current.lastPathComponent)
                                .font(.mono(12, .bold)).foregroundColor(theme.dim).lineLimit(1)
                            Text(formatBytes(store.total)).font(.mono(22, .black)).foregroundColor(theme.text)
                            if store.isLoading { ProgressView().controlSize(.small) }
                        }
                    }
                    .frame(width: 150)
                }
                .frame(minWidth: 280, idealWidth: 380, maxWidth: 380, minHeight: 280, idealHeight: 380, maxHeight: 380)
                .aspectRatio(1, contentMode: .fit)
                }

                // Lista
                VStack(alignment: .leading, spacing: 6) {
                    if store.isLoading {
                        Text(store.progress.isEmpty ? "Medindo…" : store.progress).font(.mono(10)).foregroundColor(theme.dim)
                    }
                    ScrollView {
                        VStack(spacing: 3) {
                            ForEach(Array(store.entries.enumerated()), id: \.element.id) { index, entry in
                                HStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(index < 24 ? palette[index % palette.count] : theme.dim)
                                        .frame(width: 10, height: 10)
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                                        .resizable().frame(width: 18, height: 18)
                                    Text(entry.name).font(.mono(11, entry.isFolder ? .bold : .regular)).foregroundColor(theme.text).lineLimit(1)
                                    Spacer()
                                    Text(formatBytes(entry.size)).font(.mono(11)).foregroundColor(theme.text)
                                    Text(store.total > 0 ? "\(Int(Double(entry.size) / Double(store.total) * 100))%" : "")
                                        .font(.mono(9)).foregroundColor(theme.dim).frame(width: 32, alignment: .trailing)
                                    Button { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) } label: { Image(systemName: "magnifyingglass") }
                                        .buttonStyle(.borderless).foregroundColor(theme.dim).help("Mostrar no Finder")
                                    if store.canTrash(entry) {
                                        Button { toTrash = entry } label: { Image(systemName: "trash") }
                                            .buttonStyle(.borderless).foregroundColor(theme.danger).help("Mandar para a Lixeira")
                                    }
                                }
                                .padding(.vertical, 4)
                                .padding(.horizontal, 6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(store.hovered == entry.id ? theme.primary.opacity(0.15) : Color.clear))
                                .contentShape(Rectangle())
                                .onHover { inside in store.hovered = inside ? entry.id : nil }
                                .onTapGesture {
                                    if entry.isFolder { SoundFX.shared.play(.whoosh); store.open(entry.url) }
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .vintagePanel(theme, color: theme.primary)
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { if store.entries.isEmpty && !store.isLoading { store.open(store.current) } }
        .alert("Mandar para a Lixeira?", isPresented: Binding(get: { toTrash != nil }, set: { if !$0 { toTrash = nil } })) {
            Button("Cancelar", role: .cancel) { toTrash = nil }
            Button("Mandar para a Lixeira", role: .destructive) {
                if let e = toTrash { store.trash(e, history: history) }
                toTrash = nil
            }
        } message: {
            Text("“\(toTrash?.name ?? "")” (\(formatBytes(toTrash?.size ?? 0))) vai para a Lixeira. Dá para recuperar até esvaziar a Lixeira.")
        }
    }
}

/// Anel interativo: cada fatia é uma pasta ou arquivo.
struct SunburstRing: View {
    let entries: [MapEntry]
    let total: Int64
    let palette: [Color]
    let hovered: String?
    let onTap: (MapEntry) -> Void
    let onHover: (String?) -> Void

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let outer = size / 2 - 6
            let inner = outer * 0.48
            let sum = Double(max(1, total))
            ZStack {
                ForEach(Array(slices(sum: sum).enumerated()), id: \.element.entry.id) { index, slice in
                    let isHover = hovered == slice.entry.id
                    let shape = RingSlice(center: center, inner: inner, outer: outer + (isHover ? 6 : 0), start: slice.start, end: slice.end)
                    shape
                        .fill(palette[index % palette.count].opacity(isHover ? 1 : 0.8))
                        .overlay(shape.stroke(Color.black.opacity(0.6), lineWidth: 1.5))
                        .shadow(color: palette[index % palette.count].opacity(isHover ? 0.9 : 0.4), radius: isHover ? 10 : 4)
                        .contentShape(shape)
                        .onTapGesture { onTap(slice.entry) }
                        .onHover { inside in
                            onHover(inside ? slice.entry.id : nil)
                            if inside { SoundFX.shared.play(.hover, minInterval: 0.05) }
                        }
                        .animation(.easeOut(duration: 0.15), value: isHover)
                }
            }
        }
    }

    private func slices(sum: Double) -> [(entry: MapEntry, start: Double, end: Double)] {
        var result: [(entry: MapEntry, start: Double, end: Double)] = []
        var angle = -90.0
        for e in entries {
            let sweep = Double(e.size) / sum * 360
            if sweep < 0.6 { continue }
            result.append((e, angle, angle + sweep))
            angle += sweep
        }
        return result
    }
}

struct RingSlice: Shape {
    let center: CGPoint
    let inner: CGFloat
    let outer: CGFloat
    let start: Double
    let end: Double

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: center, radius: outer, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
        p.addArc(center: center, radius: inner, startAngle: .degrees(end), endAngle: .degrees(start), clockwise: true)
        p.closeSubpath()
        return p
    }
}
