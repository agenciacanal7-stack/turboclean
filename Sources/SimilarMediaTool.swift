import SwiftUI
import AppKit
import ImageIO
import AVFoundation

struct MediaFile: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let size: Int64
    let date: Date
    let pixels: Int
}

struct MediaGroup: Identifiable, Sendable {
    let id: String
    let files: [MediaFile]   // o primeiro é o melhor (maior resolução/tamanho)
    var wasted: Int64 { files.dropFirst().reduce(0) { $0 + $1.size } }
}

enum SimilarMode: String, CaseIterable, Identifiable {
    case photos, videos, screenshots
    var id: String { rawValue }
    var title: String {
        switch self {
        case .photos: return "Fotos parecidas"
        case .videos: return "Vídeos parecidos"
        case .screenshots: return "Prints antigos"
        }
    }
    var symbol: String {
        switch self {
        case .photos: return "photo.on.rectangle.angled"
        case .videos: return "film.stack"
        case .screenshots: return "camera.viewfinder"
        }
    }
}

@MainActor
final class SimilarMediaStore: ObservableObject {
    @Published var folder: URL = FileManager.default.homeDirectoryForCurrentUser
    @Published var mode: SimilarMode = .photos
    @Published private(set) var groups: [MediaGroup] = []
    @Published private(set) var screenshots: [MediaFile] = []
    @Published var selected: Set<String> = []
    @Published private(set) var isWorking = false
    @Published private(set) var progress = ""
    @Published private(set) var hasScanned = false
    @Published var message: String?

    static let imageExts: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "gif", "bmp"]
    static let videoExts: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv"]

    var selectedSize: Int64 {
        let all = groups.flatMap { $0.files } + screenshots
        var seen = Set<String>()
        return all.filter { selected.contains($0.id) && seen.insert($0.id).inserted }.reduce(0) { $0 + $1.size }
    }

    func scan(protected: [String]) {
        guard !isWorking else { return }
        isWorking = true
        hasScanned = false
        groups = []
        screenshots = []
        selected = []
        message = nil
        let root = folder
        let mode = self.mode
        progress = "Procurando arquivos…"
        Task {
            let files = await Task.detached(priority: .userInitiated) {
                SimilarMediaStore.collect(root: root, mode: mode, protected: protected)
            }.value
            if mode == .screenshots {
                self.screenshots = files.sorted { $0.date < $1.date }
                self.selected = Set(self.screenshots.map { $0.id })
            } else {
                self.progress = "Comparando \(files.count) arquivos…"
                let found = await Task.detached(priority: .userInitiated) {
                    SimilarMediaStore.group(files, videos: mode == .videos)
                }.value
                self.groups = found.sorted { $0.wasted > $1.wasted }
                var sel = Set<String>()
                for g in self.groups { for f in g.files.dropFirst() { sel.insert(f.id) } }
                self.selected = sel
            }
            self.isWorking = false
            self.hasScanned = true
            self.progress = ""
            SoundFX.shared.play(.found)
        }
    }

    nonisolated static func collect(root: URL, mode: SimilarMode, protected: [String]) -> [MediaFile] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
        let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library").path
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else { return [] }
        var result: [MediaFile] = []
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        for case let url as URL in e {
            let path = url.path
            if path == library || protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
                e.skipDescendants(); continue
            }
            let ext = url.pathExtension.lowercased()
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let date = v.creationDate ?? v.contentModificationDate ?? Date()
            switch mode {
            case .photos:
                guard imageExts.contains(ext) else { continue }
            case .videos:
                guard videoExts.contains(ext) else { continue }
            case .screenshots:
                let n = url.lastPathComponent.lowercased()
                let isShot = n.hasPrefix("captura de tela") || n.hasPrefix("screenshot") || n.hasPrefix("screen shot") || n.hasPrefix("gravação de tela") || n.hasPrefix("screen recording")
                guard isShot, date < cutoff else { continue }
            }
            result.append(MediaFile(id: path, url: url, size: Int64(v.fileSize ?? 0), date: date, pixels: 0))
            if result.count >= 8000 { break }
        }
        return result
    }

    /// Agrupa por "impressão digital" visual (dHash de 64 bits). Diferença pequena = foto quase igual.
    nonisolated static func group(_ files: [MediaFile], videos: Bool) -> [MediaGroup] {
        var hashed: [(file: MediaFile, hash: UInt64)] = []
        for f in files {
            let result: (UInt64, Int)? = videos ? videoHash(f.url) : imageHash(f.url)
            if let r = result {
                hashed.append((MediaFile(id: f.id, url: f.url, size: f.size, date: f.date, pixels: r.1), r.0))
            }
        }
        var used = Set<Int>()
        var groups: [MediaGroup] = []
        let threshold = videos ? 8 : 6
        for i in 0..<hashed.count where !used.contains(i) {
            var members = [hashed[i].file]
            for j in (i + 1)..<max(i + 1, hashed.count) where !used.contains(j) {
                if (hashed[i].hash ^ hashed[j].hash).nonzeroBitCount <= threshold {
                    members.append(hashed[j].file)
                    used.insert(j)
                }
            }
            if members.count > 1 {
                used.insert(i)
                let ordered = members.sorted { ($0.pixels, $0.size) > ($1.pixels, $1.size) }
                groups.append(MediaGroup(id: ordered[0].id, files: ordered))
            }
        }
        return groups
    }

    nonisolated static func imageHash(_ url: URL) -> (UInt64, Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var pixels = 0
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
            let h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
            pixels = w * h
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        guard let h = dHash(thumb) else { return nil }
        return (h, pixels)
    }

    nonisolated static func videoHash(_ url: URL) -> (UInt64, Int)? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 64, height: 64)
        guard let frame = try? gen.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil) else { return nil }
        guard let h = dHash(frame) else { return nil }
        return (h, 0)
    }

    nonisolated static func dHash(_ image: CGImage) -> UInt64? {
        let w = 9, h = 8
        var pixels = [UInt8](repeating: 0, count: w * h)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var hash: UInt64 = 0
        var bit: UInt64 = 1
        for y in 0..<h {
            for x in 0..<(w - 1) {
                if pixels[y * w + x] > pixels[y * w + x + 1] { hash |= bit }
                bit <<= 1
            }
        }
        return hash
    }

    func toggle(_ f: MediaFile) {
        if selected.contains(f.id) { selected.remove(f.id) } else { selected.insert(f.id) }
    }

    func trashSelected(history: HistoryStore) {
        for g in groups where g.files.allSatisfy({ selected.contains($0.id) }) {
            message = "Em um grupo todas as fotos estavam marcadas. Deixe pelo menos uma."
            SoundFX.shared.play(.error)
            return
        }
        let all = groups.flatMap { $0.files } + screenshots
        var seen = Set<String>()
        let targets = all.filter { selected.contains($0.id) && seen.insert($0.id).inserted }
        var moved: Int64 = 0
        var count = 0
        for f in targets {
            if (try? FileManager.default.trashItem(at: f.url, resultingItemURL: nil)) != nil {
                moved += f.size
                count += 1
            }
        }
        SoundFX.shared.play(.zap)
        if count > 0 {
            history.add(HistoryEntry(date: Date(), kind: .duplicates, title: "\(mode.title) para a Lixeira", detail: "\(count) arquivos", bytes: moved))
        }
        message = "\(count) arquivos (\(formatBytes(moved))) foram para a Lixeira."
        let removed = Set(targets.map { $0.id })
        screenshots.removeAll { removed.contains($0.id) }
        groups = groups.compactMap { g in
            let rest = g.files.filter { !removed.contains($0.id) }
            return rest.count > 1 ? MediaGroup(id: g.id, files: rest) : nil
        }
        selected.subtract(removed)
    }
}

// MARK: - Miniatura

struct Thumbnail: View {
    let url: URL
    var size: CGFloat = 110
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.4))
            if let image = image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo").foregroundColor(.gray)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: url) {
            let u = url
            let s = size
            let cg = await Task.detached(priority: .utility) { () -> CGImage? in
                if SimilarMediaStore.videoExts.contains(u.pathExtension.lowercased()) {
                    let gen = AVAssetImageGenerator(asset: AVURLAsset(url: u))
                    gen.appliesPreferredTrackTransform = true
                    gen.maximumSize = CGSize(width: s * 2, height: s * 2)
                    return try? gen.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil)
                }
                guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: s * 2,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                ]
                return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
            }.value
            if let cg = cg { image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
        }
    }
}

// MARK: - Tela

struct SimilarMediaView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: SimilarMediaStore
    @EnvironmentObject var history: HistoryStore
    @State private var confirm = false

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        ScreenHeader(theme: theme, title: "Fotos Parecidas", subtitle: "Repetidas, quase iguais e prints esquecidos", symbol: "photo.stack")
                        HelpButton(theme: theme, text: "Compara o desenho de cada foto (não o nome). Fotos tiradas em sequência, cópias editadas e versões em tamanhos diferentes caem no mesmo grupo. A melhor de cada grupo (maior resolução) fica guardada; as outras vão para a Lixeira se você quiser. “Prints antigos” mostra capturas de tela com mais de 30 dias.")
                    }
                    HStack(spacing: 10) {
                        ForEach(SimilarMode.allCases) { m in
                            Button {
                                store.mode = m
                            } label: {
                                Label(m.title, systemImage: m.symbol)
                            }
                            .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: store.mode == m))
                        }
                        Spacer()
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill").foregroundColor(theme.primary).font(.system(size: 20))
                        Text((store.folder.path as NSString).abbreviatingWithTildeInPath)
                            .font(.mono(12, .bold)).foregroundColor(theme.text).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Trocar pasta") {
                            if let u = app.chooseFolder(message: "Onde procurar fotos e vídeos?", startAt: store.folder) { store.folder = u }
                        }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                        Button {
                            SoundFX.shared.play(.whoosh)
                            store.scan(protected: app.protectedFolders)
                        } label: { Label("Procurar", systemImage: "magnifyingglass") }
                        .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true))
                        .disabled(store.isWorking)
                    }
                    .padding(14)
                    .neonPanel(theme, glow: false)

                    if store.isWorking {
                        HStack(spacing: 12) {
                            TurbineView(theme: theme, speed: 0.7, size: 40)
                            Text(store.progress).font(.mono(12)).foregroundColor(theme.text)
                        }
                    }
                    if let msg = store.message {
                        Text(msg).font(.mono(11)).foregroundColor(theme.primary)
                    }

                    if store.hasScanned && !store.isWorking {
                        if store.mode == .screenshots {
                            if store.screenshots.isEmpty {
                                empty(theme, "Nenhum print antigo por aqui.")
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                                ForEach(store.screenshots) { f in tile(theme, f, badge: nil) }
                            }
                        } else {
                            if store.groups.isEmpty { empty(theme, "Nada parecido encontrado. 👾") }
                            ForEach(store.groups) { g in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Image(systemName: "square.stack.3d.down.right.fill").foregroundColor(theme.secondary)
                                        Text("\(g.files.count) parecidas").font(.mono(11, .bold)).foregroundColor(theme.text)
                                        Spacer()
                                        Text("−\(formatBytes(g.wasted))").font(.mono(11, .bold)).foregroundColor(theme.secondary)
                                    }
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 10) {
                                            ForEach(Array(g.files.enumerated()), id: \.element.id) { i, f in
                                                tile(theme, f, badge: i == 0 ? "melhor" : nil)
                                            }
                                        }
                                    }
                                }
                                .padding(12)
                                .neonPanel(theme, color: theme.secondary, glow: false)
                            }
                        }
                    }
                }
                .padding(26)
            }
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundColor(theme.primary)
                Text("\(store.selected.count)  •  \(formatBytes(store.selectedSize))")
                    .font(.mono(17, .black)).foregroundColor(theme.text)
                Spacer()
                Button { confirm = true } label: { Label("Mandar para a Lixeira", systemImage: "trash") }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                    .disabled(store.selected.isEmpty || store.isWorking)
            }
            .padding(.horizontal, 26).padding(.vertical, 14)
            .background(theme.panel.opacity(0.8))
        }
        .alert("Mandar para a Lixeira?", isPresented: $confirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Mandar") { store.trashSelected(history: history) }
        } message: {
            Text("\(store.selected.count) arquivos (\(formatBytes(store.selectedSize))) vão para a Lixeira. Dá para recuperar até esvaziar.")
        }
    }

    private func empty(_ theme: Theme, _ text: String) -> some View {
        Text(text).font(.mono(12)).foregroundColor(theme.text)
    }

    private func tile(_ theme: Theme, _ f: MediaFile, badge: String?) -> some View {
        let on = store.selected.contains(f.id)
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Thumbnail(url: f.url, size: 120)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? theme.secondary : theme.primary.opacity(0.3), lineWidth: on ? 3 : 1))
                    .opacity(on ? 0.6 : 1)
                    .onTapGesture { SoundFX.shared.play(.toggle); store.toggle(f) }
                Image(systemName: on ? "trash.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(on ? theme.secondary : theme.primary)
                    .padding(4)
                if let badge = badge {
                    Pill(badge, color: theme.primary).padding(4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .frame(width: 120, height: 120)
            Text(f.url.lastPathComponent).font(.mono(9)).foregroundColor(theme.text).lineLimit(1).frame(width: 120, alignment: .leading)
            Text(formatBytes(f.size)).font(.mono(9)).foregroundColor(theme.dim)
        }
        .contextMenu {
            Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([f.url]) }
            Button("Abrir") { NSWorkspace.shared.open(f.url) }
        }
    }
}

/// Botão "?" que explica uma função de forma limpa e rápida.
struct HelpButton: View {
    let theme: Theme
    let text: String
    var compact: Bool = false
    @State private var show = false
    @State private var hover = false

    var body: some View {
        Button {
            SoundFX.shared.play(.click)
            show.toggle()
        } label: {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(hover || show ? 0.24 : 0.12))
                Circle()
                    .stroke(theme.accent.opacity(hover || show ? 0.85 : 0.4), lineWidth: 1)
                Text("?")
                    .font(.system(size: compact ? 11 : 13, weight: .heavy, design: .rounded))
                    .foregroundColor(theme.accent)
            }
            .frame(width: compact ? 22 : 26, height: compact ? 22 : 26)
            .scaleEffect(hover ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .help("O que é isso?")
        .popover(isPresented: $show, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.circle.fill")
                        .foregroundColor(theme.accent)
                    Text("Para que serve")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(theme.accent)
                }
                Text(text)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundColor(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 300, alignment: .leading)
            .padding(16)
            .background(theme.panel)
        }
    }
}
