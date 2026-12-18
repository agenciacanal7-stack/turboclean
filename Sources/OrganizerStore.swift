import SwiftUI
import AppKit

enum OrganizeMode: String, CaseIterable, Identifiable {
    case type, date, subject, content

    var id: String { rawValue }

    var title: String {
        switch self {
        case .type: return "Por tipo"
        case .date: return "Por data"
        case .subject: return "Por assunto"
        case .content: return "Por conteúdo (IA)"
        }
    }

    var detail: String {
        switch self {
        case .type: return "Imagens, Vídeos, PDFs, Planilhas…"
        case .date: return "Uma pasta por ano e por mês"
        case .subject: return "Pelas palavras do nome do arquivo"
        case .content: return "A IA olha dentro das fotos e PDFs"
        }
    }

    var symbol: String {
        switch self {
        case .type: return "square.grid.2x2"
        case .date: return "calendar"
        case .subject: return "tag"
        case .content: return "brain.head.profile"
        }
    }
}

struct SubjectRule: Codable, Identifiable, Hashable {
    var id = UUID()
    /// Palavras separadas por vírgula. Basta uma aparecer no nome do arquivo.
    var keywords: String
    var folder: String
    /// Cria subpastas Ano/Mês dentro da pasta do assunto.
    var byDate: Bool
    /// Só vale para estas extensões (vazio = todas). Ex.: "pdf, jpg"
    var extensions: String = ""

    var keywordList: [String] {
        keywords.split(separator: ",").map { OrganizerStore.normalize(String($0)) }.filter { !$0.isEmpty }
    }

    var extensionList: [String] {
        extensions.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ".", with: "")
        }.filter { !$0.isEmpty }
    }

    static let defaults: [SubjectRule] = [
        SubjectRule(keywords: "boleto, fatura, nota fiscal, nf-e, nfe, recibo, comprovante, extrato, pix, imposto, irpf, darf", folder: "Financeiro", byDate: true),
        SubjectRule(keywords: "contrato, termo, acordo, aditivo, procuração", folder: "Contratos", byDate: false),
        SubjectRule(keywords: "rg, cpf, cnh, passaporte, certidão, título de eleitor, comprovante de residência", folder: "Documentos Pessoais", byDate: false),
        SubjectRule(keywords: "proposta, orçamento, relatório, briefing, apresentação, reunião", folder: "Trabalho", byDate: true),
        SubjectRule(keywords: "captura de tela, screenshot, screen shot", folder: "Prints de Tela", byDate: true),
        SubjectRule(keywords: "whatsapp", folder: "WhatsApp", byDate: true),
        SubjectRule(keywords: "aula, curso, apostila, certificado, prova", folder: "Estudos", byDate: false),
        SubjectRule(keywords: "currículo, curriculo, cv", folder: "Currículos", byDate: false),
    ]
}

struct PlannedMove: Identifiable, Hashable {
    let id: String
    let source: URL
    let destination: String  // caminho relativo, ex.: "Imagens" ou "2025/03 - Março"
    let size: Int64
}

@MainActor
final class OrganizerStore: ObservableObject {
    @Published var folder: URL?
    @Published var mode: OrganizeMode = .type
    @Published var plan: [PlannedMove] = []
    @Published var excluded: Set<String> = []
    @Published private(set) var isWorking = false
    @Published private(set) var isPlanning = false
    private var planToken = 0
    @Published var message: String?
    @Published var errorMessage: String?
    /// Por assunto: o que fazer com arquivos que não batem com nenhuma regra.
    @Published var unmatchedToOthers = false
    @Published var rules: [SubjectRule] {
        didSet { saveRules() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: "subjectRules"),
           let saved = try? JSONDecoder().decode([SubjectRule].self, from: data) {
            rules = saved
        } else {
            rules = SubjectRule.defaults
        }
    }

    private func saveRules() {
        if let data = try? JSONEncoder().encode(rules) {
            UserDefaults.standard.set(data, forKey: "subjectRules")
        }
    }

    func resetRules() { rules = SubjectRule.defaults }

    var groupedPlan: [(destination: String, moves: [PlannedMove])] {
        let groups = Dictionary(grouping: plan, by: { $0.destination })
        return groups.keys.sorted().map { (destination: $0, moves: groups[$0] ?? []) }
    }

    var activeMoves: [PlannedMove] { plan.filter { !excluded.contains($0.id) } }

    // MARK: - Escolha da pasta

    /// Pastas que não podem ser organizadas (o próprio usuário, Biblioteca, sistema, apps).
    func validate(_ url: URL) -> String? {
        let fm = FileManager.default
        let path = url.standardizedFileURL.path
        let home = fm.homeDirectoryForCurrentUser.standardizedFileURL.path
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return "Isso não é uma pasta."
        }
        if path == "/" || path == home || path == "/Volumes" {
            return "Escolha uma pasta específica (por exemplo Downloads ou Mesa), não o disco inteiro."
        }
        let blocked = ["/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/private", "/opt", "/cores", home + "/Library", home + "/Applications"]
        if blocked.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            return "Essa pasta é do sistema ou de aplicativos. Por segurança, o TurboClean não organiza ela."
        }
        if url.pathExtension.lowercased() == "app" || url.pathExtension.lowercased().hasSuffix("library") {
            return "Isso é um pacote (app ou biblioteca), não uma pasta comum."
        }
        guard path.hasPrefix(home + "/") || path.hasPrefix("/Volumes/") else {
            return "Escolha uma pasta dentro da sua pasta de usuário ou de um disco externo."
        }
        return nil
    }

    func setFolder(_ url: URL, protected: [String]) {
        if let problem = validate(url) {
            errorMessage = problem
            return
        }
        let path = url.standardizedFileURL.path
        if protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            errorMessage = "Essa pasta está na sua lista de pastas protegidas."
            return
        }
        errorMessage = nil
        message = nil
        folder = url
        buildPlan()
    }

    // MARK: - Plano

    func buildPlan() {
        guard let folder = folder else { plan = []; return }
        excluded = []
        if mode == .content {
            // A IA leva alguns segundos: roda em segundo plano.
            planToken += 1
            let token = planToken
            isPlanning = true
            plan = []
            let rules = self.rules, others = unmatchedToOthers
            Task.detached(priority: .userInitiated) {
                let result = OrganizerStore.computePlan(folder: folder, mode: .content, rules: rules, unmatchedToOthers: others, minAge: 0)
                await MainActor.run {
                    guard token == self.planToken else { return }
                    self.plan = result
                    self.isPlanning = false
                }
            }
            return
        }
        isPlanning = false
        plan = Self.computePlan(folder: folder, mode: mode, rules: rules, unmatchedToOthers: unmatchedToOthers, minAge: 0)
    }

    /// Arquivos soltos (só no primeiro nível) da pasta e para onde cada um vai.
    nonisolated static func computePlan(folder: URL, mode: OrganizeMode, rules: [SubjectRule], unmatchedToOthers: Bool, minAge: TimeInterval) -> [PlannedMove] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey, .creationDateKey, .fileSizeKey, .isHiddenKey]
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let now = Date()
        var result: [PlannedMove] = []
        for file in files {
            guard let v = try? file.resourceValues(forKeys: Set(keys)),
                  v.isRegularFile == true, v.isSymbolicLink != true, v.isPackage != true, v.isHidden != true else { continue }
            // Ignora downloads em andamento.
            let ext = file.pathExtension.lowercased()
            if ["download", "crdownload", "part", "partial", "tmp"].contains(ext) { continue }
            if minAge > 0, let mod = v.contentModificationDate, now.timeIntervalSince(mod) < minAge { continue }
            let date = v.creationDate ?? v.contentModificationDate ?? Date()
            guard let destination = destinationFor(file: file, date: date, mode: mode, rules: rules, unmatchedToOthers: unmatchedToOthers) else { continue }
            result.append(PlannedMove(id: file.path, source: file, destination: destination, size: Int64(v.fileSize ?? 0)))
        }
        return result.sorted { $0.source.lastPathComponent.localizedStandardCompare($1.source.lastPathComponent) == .orderedAscending }
    }

    nonisolated static func destinationFor(file: URL, date: Date, mode: OrganizeMode, rules: [SubjectRule], unmatchedToOthers: Bool) -> String? {
        switch mode {
        case .content:
            return ContentAI.folder(for: file, rules: rules)
        case .type:
            return Self.typeFolder(for: file.pathExtension.lowercased())
        case .date:
            return Self.dateFolder(date)
        case .subject:
            let name = Self.normalize(file.deletingPathExtension().lastPathComponent)
            let ext = file.pathExtension.lowercased()
            for rule in rules {
                let exts = rule.extensionList
                if !exts.isEmpty && !exts.contains(ext) { continue }
                if rule.keywordList.contains(where: { Self.matches(keyword: $0, in: name) }) {
                    let folderName = Self.sanitize(rule.folder)
                    guard !folderName.isEmpty else { continue }
                    return rule.byDate ? folderName + "/" + Self.dateFolder(date) : folderName
                }
            }
            return unmatchedToOthers ? "Outros" : nil
        }
    }

    /// Move os arquivos. Só mexe em arquivos que estão diretamente dentro da pasta.
    nonisolated static func perform(_ moves: [PlannedMove], in folder: URL, protected: [String]) -> (records: [MoveRecord], created: [String], failures: Int) {
        let fm = FileManager.default
        var records: [MoveRecord] = []
        var createdFolders: [String] = []
        var failures = 0
        let root = folder.standardizedFileURL.path
        for move in moves {
            let source = move.source.standardizedFileURL
            guard source.deletingLastPathComponent().path == root,
                  !protected.contains(where: { source.path == $0 || source.path.hasPrefix($0 + "/") }),
                  fm.fileExists(atPath: source.path) else {
                failures += 1
                continue
            }
            var destDir = folder
            for component in move.destination.split(separator: "/") {
                destDir = destDir.appendingPathComponent(String(component), isDirectory: true)
                if !fm.fileExists(atPath: destDir.path) {
                    do {
                        try fm.createDirectory(at: destDir, withIntermediateDirectories: false)
                        createdFolders.append(destDir.path)
                    } catch {
                        break
                    }
                }
            }
            let target = Self.uniqueURL(in: destDir, for: source.lastPathComponent)
            do {
                try fm.moveItem(at: source, to: target)
                records.append(MoveRecord(from: source.path, to: target.path))
            } catch {
                failures += 1
            }
        }
        return (records, createdFolders, failures)
    }

    // MARK: - Aplicar

    func apply(history: HistoryStore, protected: [String]) {
        guard let folder = folder, !isWorking else { return }
        let moves = activeMoves
        guard !moves.isEmpty else { return }
        isWorking = true
        let result = Self.perform(moves, in: folder, protected: protected)
        let folderCount = Set(moves.map { $0.destination }).count
        if !result.records.isEmpty {
            history.add(HistoryEntry(
                date: Date(), kind: .organize,
                title: "Organizou \(folder.lastPathComponent) (\(mode.title.lowercased()))",
                detail: "\(result.records.count) arquivos em \(folderCount) pastas",
                bytes: moves.reduce(0) { $0 + $1.size },
                moves: result.records,
                createdFolders: result.created
            ))
        }
        message = result.failures == 0
            ? "Pronto! \(result.records.count) arquivos organizados em \(folderCount) pastas. Dá para desfazer no Histórico."
            : "\(result.records.count) arquivos organizados. \(result.failures) não puderam ser movidos (talvez estejam abertos)."
        isWorking = false
        buildPlan()
    }

    // MARK: - Regras de classificação

    nonisolated static func typeFolder(for ext: String) -> String {
        switch ext {
        case "jpg", "jpeg", "png", "gif", "heic", "heif", "webp", "bmp", "tif", "tiff", "raw", "cr2", "nef", "arw", "dng", "svg", "ico":
            return "Imagens"
        case "mp4", "mov", "m4v", "avi", "mkv", "wmv", "flv", "webm", "3gp", "mpg", "mpeg":
            return "Vídeos"
        case "mp3", "m4a", "wav", "aac", "flac", "ogg", "opus", "aiff", "aif", "wma", "amr":
            return "Áudios"
        case "pdf":
            return "PDFs"
        case "doc", "docx", "pages", "txt", "rtf", "odt", "md", "rtfd":
            return "Documentos"
        case "xls", "xlsx", "numbers", "csv", "ods", "tsv":
            return "Planilhas"
        case "ppt", "pptx", "key", "odp":
            return "Apresentações"
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz":
            return "Compactados"
        case "dmg", "pkg", "mpkg", "iso", "exe", "msi":
            return "Instaladores"
        case "psd", "ai", "fig", "sketch", "xd", "indd", "eps", "afdesign", "afphoto", "cdr":
            return "Design"
        case "ttf", "otf", "woff", "woff2":
            return "Fontes"
        case "html", "css", "js", "ts", "json", "xml", "py", "swift", "java", "c", "cpp", "h", "php", "rb", "go", "sh", "sql", "yml", "yaml":
            return "Código"
        case "epub", "mobi", "azw", "azw3":
            return "Livros"
        default:
            return "Outros"
        }
    }

    nonisolated static let monthNames = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]

    nonisolated static func dateFolder(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        let year = c.year ?? 2000
        let month = c.month ?? 1
        return String(format: "%04d/%02d - %@", year, month, monthNames[max(0, min(11, month - 1))])
    }

    /// Minúsculas e sem acentos, trocando _ - . por espaço.
    nonisolated static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
        let spaced = folded.map { ch -> Character in
            ("_-.".contains(ch)) ? " " : ch
        }
        return String(spaced).trimmingCharacters(in: .whitespaces)
    }

    /// A palavra tem que aparecer inteira (evita "rg" casar com "carga").
    nonisolated static func matches(keyword: String, in name: String) -> Bool {
        var searchRange = name.startIndex..<name.endIndex
        while let range = name.range(of: keyword, range: searchRange) {
            let beforeOK = range.lowerBound == name.startIndex || !name[name.index(before: range.lowerBound)].isLetter
            let afterOK = range.upperBound == name.endIndex || !name[range.upperBound].isLetter
            if beforeOK && afterOK { return true }
            searchRange = range.upperBound..<name.endIndex
        }
        return false
    }

    nonisolated static func sanitize(_ folder: String) -> String {
        folder
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    nonisolated static func uniqueURL(in folder: URL, for name: String) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var n = 2
        repeat {
            let newName = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
            candidate = folder.appendingPathComponent(newName)
            n += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }
}
