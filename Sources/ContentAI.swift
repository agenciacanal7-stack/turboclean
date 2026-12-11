import SwiftUI
import AppKit
import Vision
import PDFKit
import QuickLookThumbnailing

// MARK: - IA do próprio Mac (Vision + PDFKit, roda offline)

enum ContentAI {
    static let imageExts: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "bmp", "gif"]
    static let videoExts: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "3gp"]

    /// Rótulos do Vision (inglês) -> palavras em português para a busca.
    static let pt: [String: [String]] = [
        "beach": ["praia", "mar"], "ocean": ["oceano", "mar"], "sea": ["mar"], "sand": ["areia", "praia"],
        "mountain": ["montanha", "serra"], "sky": ["céu"], "sunset_sunrise": ["pôr do sol", "nascer do sol"],
        "forest": ["floresta", "mata"], "tree": ["árvore"], "plant": ["planta"], "flower": ["flor"],
        "snow": ["neve"], "water": ["água"], "lake": ["lago"], "river": ["rio"], "waterfall": ["cachoeira"],
        "people": ["pessoas", "gente"], "adult": ["pessoa", "adulto"], "child": ["criança"], "baby": ["bebê"],
        "portrait": ["retrato"], "selfie": ["selfie"], "crowd": ["multidão"], "wedding": ["casamento"],
        "party": ["festa"], "birthday": ["aniversário"], "food": ["comida"], "dessert": ["sobremesa", "doce"],
        "drink": ["bebida"], "fruit": ["fruta"], "pizza": ["pizza"], "cake": ["bolo"], "coffee": ["café"],
        "animal": ["animal"], "dog": ["cachorro", "cão"], "cat": ["gato"], "bird": ["pássaro"], "horse": ["cavalo"],
        "car": ["carro"], "vehicle": ["veículo"], "motorcycle": ["moto"], "bicycle": ["bicicleta"], "airplane": ["avião"],
        "boat": ["barco"], "building": ["prédio"], "city": ["cidade"], "house": ["casa"], "interior_room": ["sala", "quarto"],
        "document": ["documento"], "text": ["texto"], "receipt": ["recibo", "nota"], "screenshot": ["print", "captura de tela"],
        "computer": ["computador"], "phone": ["celular"], "sport": ["esporte"], "soccer": ["futebol"],
        "night_sky": ["céu noturno"], "christmas": ["natal"], "music": ["música"], "concert": ["show"],
    ]

    static let categoryRules: [(folder: String, words: [String])] = [
        ("Pessoas", ["people", "adult", "child", "baby", "portrait", "selfie", "crowd", "wedding", "party", "birthday", "face"]),
        ("Paisagens e Natureza", ["beach", "ocean", "sea", "mountain", "sky", "sunset", "forest", "tree", "landscape", "snow", "lake", "river", "waterfall", "flower", "plant", "outdoor", "nature"]),
        ("Comida", ["food", "dessert", "drink", "fruit", "pizza", "cake", "coffee", "meal", "dish"]),
        ("Animais", ["animal", "dog", "cat", "bird", "horse", "pet"]),
        ("Veículos", ["car", "vehicle", "motorcycle", "bicycle", "airplane", "boat", "truck"]),
        ("Lugares e Cidades", ["building", "city", "house", "street", "architecture", "interior_room", "structure"]),
    ]

    /// Rótulos (inglês) com confiança.
    static func labels(forImage url: URL) -> [String] {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 512,
                kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return [] }
        let req = VNClassifyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        try? handler.perform([req])
        let obs = (req.results ?? []).filter { $0.confidence > 0.25 }.prefix(12)
        return obs.map { $0.identifier }
    }

    /// Texto que aparece na imagem (OCR rápido).
    static func text(inImage url: URL) -> String {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 1600,
                kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { return "" }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .fast
        req.recognitionLanguages = ["pt-BR", "en-US"]
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }

    static func text(inPDF url: URL, pages: Int = 3) -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        var out = ""
        for i in 0..<min(pages, doc.pageCount) {
            out += (doc.page(at: i)?.string ?? "") + " "
            if out.count > 6000 { break }
        }
        return out
    }

    /// Pasta para o organizador "por conteúdo".
    static func folder(for file: URL, rules: [SubjectRule]) -> String? {
        let ext = file.pathExtension.lowercased()
        if imageExts.contains(ext) {
            let name = file.lastPathComponent.lowercased()
            if name.contains("captura de tela") || name.contains("screenshot") || name.contains("screen shot") { return "Prints de Tela" }
            let labels = Self.labels(forImage: file)
            if labels.contains(where: { $0.contains("document") || $0.contains("receipt") || $0.contains("text") || $0.contains("screenshot") }) {
                let txt = OrganizerStore.normalize(Self.text(inImage: file))
                if let r = subject(for: txt, rules: rules) { return r }
                return "Documentos e Prints"
            }
            for rule in categoryRules where labels.contains(where: { l in rule.words.contains(where: { l.contains($0) }) }) {
                return "Fotos/" + rule.folder
            }
            return "Fotos/Outras"
        }
        if videoExts.contains(ext) { return "Vídeos" }
        if ext == "pdf" {
            let txt = OrganizerStore.normalize(Self.text(inPDF: file) + " " + file.deletingPathExtension().lastPathComponent)
            return subject(for: txt, rules: rules) ?? "PDFs"
        }
        return OrganizerStore.typeFolder(for: ext)
    }

    private static func subject(for normalizedText: String, rules: [SubjectRule]) -> String? {
        for rule in rules where rule.keywordList.contains(where: { OrganizerStore.matches(keyword: $0, in: normalizedText) }) {
            let f = OrganizerStore.sanitize(rule.folder)
            if !f.isEmpty { return f }
        }
        return nil
    }
}

// MARK: - Busca por conteúdo

struct IndexedFile: Codable, Identifiable, Hashable {
    var id: String { path }
    let path: String
    let modified: Double
    let size: Int64
    let words: String  // tudo normalizado: nome + rótulos (pt/en) + texto
}

@MainActor
final class ContentSearchStore: ObservableObject {
    @Published private(set) var index: [String: IndexedFile] = [:]
    @Published private(set) var isIndexing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var indexedNow = 0
    @Published var query = ""
    @Published private(set) var results: [IndexedFile] = []
    @Published var roots: [String]

    private let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("TurboClean", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("indice-busca.json")
    }()

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        roots = UserDefaults.standard.stringArray(forKey: "searchRoots")
            ?? ["Pictures", "Downloads", "Desktop", "Documents"].map { home.appendingPathComponent($0).path }
        if let data = try? Data(contentsOf: fileURL), let list = try? JSONDecoder().decode([IndexedFile].self, from: data) {
            index = Dictionary(uniqueKeysWithValues: list.map { ($0.path, $0) })
        }
    }

    func addRoot(_ url: URL) {
        guard !roots.contains(url.path) else { return }
        roots.append(url.path)
        UserDefaults.standard.set(roots, forKey: "searchRoots")
    }

    func removeRoot(_ path: String) {
        roots.removeAll { $0 == path }
        UserDefaults.standard.set(roots, forKey: "searchRoots")
    }

    /// Lê fotos e PDFs das pastas escolhidas. Só reprocessa o que mudou.
    func reindex() {
        guard !isIndexing else { return }
        isIndexing = true
        progress = 0
        indexedNow = 0
        let roots = self.roots
        let old = index
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            var files: [(URL, Double, Int64)] = []
            for root in roots {
                guard let e = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey],
                                            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else { continue }
                for case let url as URL in e {
                    let ext = url.pathExtension.lowercased()
                    guard ContentAI.imageExts.contains(ext) || ext == "pdf" else { continue }
                    guard let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
                    files.append((url, v.contentModificationDate?.timeIntervalSince1970 ?? 0, Int64(v.fileSize ?? 0)))
                    if files.count >= 30_000 { break }
                }
            }
            var newIndex: [String: IndexedFile] = [:]
            let total = max(1, files.count)
            for (i, item) in files.enumerated() {
                let (url, mod, size) = item
                if let existing = old[url.path], existing.modified == mod {
                    newIndex[url.path] = existing
                } else {
                    var words = url.deletingPathExtension().lastPathComponent + " "
                    if url.pathExtension.lowercased() == "pdf" {
                        words += ContentAI.text(inPDF: url, pages: 2)
                    } else {
                        let labels = ContentAI.labels(forImage: url)
                        for l in labels { words += " " + l.replacingOccurrences(of: "_", with: " ") + " " + (ContentAI.pt[l] ?? []).joined(separator: " ") }
                        if labels.contains(where: { $0.contains("document") || $0.contains("text") || $0.contains("receipt") || $0.contains("screenshot") }) {
                            words += " " + ContentAI.text(inImage: url)
                        }
                    }
                    newIndex[url.path] = IndexedFile(path: url.path, modified: mod, size: size, words: String(OrganizerStore.normalize(words).prefix(4000)))
                }
                if i % 25 == 0 {
                    let p = Double(i) / Double(total)
                    let n = i
                    await MainActor.run { self.progress = p; self.indexedNow = n }
                }
            }
            let final = newIndex
            await MainActor.run {
                self.index = final
                self.isIndexing = false
                self.progress = 1
                self.save()
                self.search()
                SoundFX.shared.play(.success)
            }
        }
    }

    private func save() {
        let list = Array(index.values)
        let url = fileURL
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(list) { try? data.write(to: url) }
        }
    }

    func search() {
        let terms = OrganizerStore.normalize(query).split(separator: " ").map(String.init).filter { $0.count >= 2 }
        guard !terms.isEmpty else { results = []; return }
        results = index.values
            .filter { f in terms.allSatisfy { f.words.contains($0) } }
            .sorted { $0.modified > $1.modified }
            .prefix(300)
            .map { $0 }
        if !results.isEmpty { GameStore.shared.searched() }
    }
}

struct ContentSearchView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ContentSearchStore

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    ScreenHeader(theme: theme, title: "Busca por conteúdo", subtitle: "Ache fotos e PDFs pelo que tem dentro", symbol: "text.viewfinder")
                    HelpButton(theme: theme, text: "A IA do próprio Mac (offline) lê o texto das fotos e PDFs e reconhece o que aparece nas imagens: praia, comida, cachorro, recibo, documento… Primeiro clique em Indexar (só da primeira vez demora; depois ele só lê o que mudou). Aí é só digitar: “recibo amazon”, “praia”, “nota fiscal”, “cachorro”.")
                }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .bold)).foregroundColor(theme.primary)
                    TextField("Ex.: recibo amazon, praia, nota fiscal, cachorro…", text: $store.query)
                        .textFieldStyle(.plain)
                        .font(.mono(16, .bold))
                        .foregroundColor(theme.text)
                        .onSubmit { store.search() }
                        .onChange(of: store.query) { _ in store.search() }
                }
                .padding(14)
                .neonPanel(theme, glow: true)

                HStack(spacing: 12) {
                    Button { store.reindex() } label: {
                        Label(store.isIndexing ? "Lendo… \(store.indexedNow)" : "Indexar agora", systemImage: "brain.head.profile")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                    .disabled(store.isIndexing)
                    if store.isIndexing {
                        NeonProgressBar(theme: theme, value: store.progress).frame(maxWidth: 260, maxHeight: 10)
                    }
                    Text("\(store.index.count) arquivos lidos").font(.mono(10)).foregroundColor(theme.dim)
                    Spacer()
                    Menu {
                        ForEach(store.roots, id: \.self) { r in
                            Button("Remover \((r as NSString).abbreviatingWithTildeInPath)") { store.removeRoot(r) }
                        }
                        Divider()
                        Button("Adicionar pasta ou HD…") {
                            let p = NSOpenPanel()
                            p.canChooseDirectories = true
                            p.canChooseFiles = false
                            if p.runModal() == .OK, let u = p.url { store.addRoot(u) }
                        }
                    } label: { Label("Onde procurar (\(store.roots.count))", systemImage: "folder") }
                    .frame(maxWidth: 220)
                }

                if !store.query.isEmpty {
                    Text("\(store.results.count) resultados").font(.mono(11, .bold)).foregroundColor(theme.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(store.results) { f in
                        let url = URL(fileURLWithPath: f.path)
                        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                            VStack(spacing: 6) {
                                FileThumb(url: url, size: 130)
                                    .frame(height: 110)
                                Text(url.lastPathComponent).font(.mono(10, .bold)).foregroundColor(theme.text).lineLimit(1).truncationMode(.middle)
                                Text(formatBytes(f.size)).font(.mono(9)).foregroundColor(theme.dim)
                            }
                            .padding(8)
                            .neonPanel(theme, glow: false)
                        }
                        .buttonStyle(.plain)
                        .help(url.path)
                    }
                }
            }
            .padding(26)
        }
    }
}

/// Miniatura de qualquer arquivo (Quick Look).
struct FileThumb: View {
    let url: URL
    var size: CGFloat = 120
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().padding(20).opacity(0.7)
            }
        }
        .task(id: url) {
            let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
                image = rep.nsImage
            }
        }
    }
}
