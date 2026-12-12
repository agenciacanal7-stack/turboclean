import SwiftUI
import AppKit
import CryptoKit

// MARK: - Atualização automática (GitHub Releases)

/// Confere a última versão publicada no GitHub. Se for mais nova, mostra "Bora dar um upgrade!".
/// Um clique baixa, confere a assinatura do arquivo (SHA-256), troca o app e abre a versão nova.
@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()
    nonisolated static let repo = "agenciacanal7-stack/turboclean"

    struct Release: Equatable {
        let tag: String
        let version: String
        let build: Int
        let notes: String
        let published: Date?
        let zipURL: URL?
        let zipSHA: URL?
        let pkgURL: URL?
        let pkgSHA: URL?
    }

    enum Phase: Equatable {
        case idle, checking, upToDate, available
        case downloading(Double)
        case installing
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var latest: Release?
    @Published private(set) var lastCheck: Date?
    @Published var showSheet = false
    @Published var autoCheck: Bool {
        didSet { UserDefaults.standard.set(autoCheck, forKey: "autoUpdateCheck") }
    }

    private var timer: Timer?

    private init() {
        autoCheck = UserDefaults.standard.object(forKey: "autoUpdateCheck") as? Bool ?? true
    }

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }
    var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0 }

    var updateAvailable: Bool {
        guard let latest else { return false }
        return latest.build > currentBuild
    }

    /// Começa a conferir: ao abrir e a cada 6 horas.
    func start() {
        guard timer == nil else { return }
        if autoCheck { Task { await check() } }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in
                if UpdateManager.shared.autoCheck { await UpdateManager.shared.check() }
            }
        }
    }

    func check(manual: Bool = false) async {
        switch phase {
        case .downloading, .installing, .checking: return
        default: break
        }
        phase = .checking
        do {
            let rel = try await Self.fetchLatest()
            latest = rel
            lastCheck = Date()
            if rel.build > currentBuild {
                phase = .available
                if !manual { SoundFX.shared.play(.found) }
            } else {
                phase = .upToDate
            }
        } catch {
            lastCheck = Date()
            phase = manual ? .failed("Não consegui ver as novidades: \(error.localizedDescription)") : .idle
        }
    }

    nonisolated static func parseTag(_ tag: String) -> (version: String, build: Int)? {
        // v4.0-build31
        guard let r = tag.range(of: "-build") else { return nil }
        let version = String(tag[..<r.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard let build = Int(tag[r.upperBound...]) else { return nil }
        return (version, build)
    }

    nonisolated static func fetchLatest() async throws -> Release {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { throw GeminiError(message: "URL") }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("TurboClean-Updater", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let parsed = parseTag(tag) else {
            throw GeminiError(message: "o GitHub não respondeu como esperado")
        }
        var assets: [String: URL] = [:]
        for a in (json["assets"] as? [[String: Any]]) ?? [] {
            if let name = a["name"] as? String, let s = a["browser_download_url"] as? String, let u = URL(string: s) {
                assets[name] = u
            }
        }
        let iso = ISO8601DateFormatter()
        return Release(
            tag: tag,
            version: parsed.version,
            build: parsed.build,
            notes: (json["body"] as? String) ?? "",
            published: (json["published_at"] as? String).flatMap { iso.date(from: $0) },
            zipURL: assets["TurboClean.zip"],
            zipSHA: assets["TurboClean.zip.sha256"],
            pkgURL: assets["TurboClean.pkg"],
            pkgSHA: assets["TurboClean.pkg.sha256"]
        )
    }

    // MARK: Instalar

    private var appURL: URL { Bundle.main.bundleURL }

    /// O app pode ser trocado sem senha? (desde a 4.0 o instalador deixa o app no nome do usuário)
    private var canReplaceWithoutPassword: Bool {
        let fm = FileManager.default
        return fm.isWritableFile(atPath: appURL.deletingLastPathComponent().path)
            && fm.isWritableFile(atPath: appURL.path)
            && fm.isWritableFile(atPath: appURL.appendingPathComponent("Contents").path)
    }

    func install() {
        guard let rel = latest else { return }
        switch phase {
        case .downloading, .installing: return
        default: break
        }
        SoundFX.shared.play(.turbo)
        phase = .downloading(0)
        let usePkg = !canReplaceWithoutPassword || rel.zipURL == nil
        Task {
            do {
                guard let url = usePkg ? rel.pkgURL : rel.zipURL else {
                    throw GeminiError(message: "a versão nova ainda não tem o arquivo de instalação.")
                }
                let file = try await Downloader.download(url) { p in
                    Task { @MainActor in UpdateManager.shared.phase = .downloading(p) }
                }
                phase = .installing
                if let shaURL = usePkg ? rel.pkgSHA : rel.zipSHA {
                    try await Self.verify(file: file, shaURL: shaURL)
                }
                if usePkg {
                    try await Self.installPkg(file)
                    relaunch(swapScript: nil)
                } else {
                    let newApp = try await Self.unzip(file, expectBuild: rel.build)
                    relaunch(swapScript: (newApp, appURL))
                }
            } catch {
                phase = .failed("O upgrade não deu certo: \(error.localizedDescription) Nada foi mudado no app.")
                SoundFX.shared.play(.error)
            }
        }
    }

    nonisolated static func verify(file: URL, shaURL: URL) async throws {
        let (data, _) = try await URLSession.shared.data(from: shaURL)
        let expected = (String(data: data, encoding: .utf8) ?? "").split(separator: " ").first.map(String.init)?.lowercased() ?? ""
        guard expected.count == 64 else { return }
        let actual = try await Task.detached(priority: .userInitiated) { () -> String in
            let h = try FileHandle(forReadingFrom: file)
            defer { try? h.close() }
            var hasher = SHA256()
            while let chunk = try h.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
                hasher.update(data: chunk)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }.value
        guard actual == expected else {
            throw GeminiError(message: "o arquivo baixado veio diferente do publicado (segurança).")
        }
    }

    nonisolated static func unzip(_ zip: URL, expectBuild: Int) async throws -> URL {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("turboclean-upgrade-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        try await run("/usr/bin/ditto", ["-x", "-k", zip.path, dest.path])
        let app = dest.appendingPathComponent("TurboClean.app")
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == "com.turboclean.app",
              let b = bundle.infoDictionary?["CFBundleVersion"] as? String, Int(b) ?? 0 >= expectBuild else {
            throw GeminiError(message: "o pacote baixado não é o TurboClean esperado.")
        }
        try? await run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return app
    }

    nonisolated static func installPkg(_ pkg: URL) async throws {
        // Pede a senha do Mac uma vez (instalações antigas eram do administrador).
        let cmd = "/usr/sbin/installer -pkg '\(pkg.path)' -target /"
        let script = "do shell script \"\(cmd)\" with administrator privileges with prompt \"O TurboClean quer instalar a versão nova.\""
        try await run("/usr/bin/osascript", ["-e", script])
    }

    nonisolated static func run(_ tool: String, _ args: [String]) async throws {
        try await Task.detached(priority: .userInitiated) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            p.waitUntilExit()
            if p.terminationStatus != 0 {
                let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                if msg.contains("-128") { throw GeminiError(message: "a senha foi cancelada.") }
                throw GeminiError(message: "\((tool as NSString).lastPathComponent) falhou. \(msg.prefix(120))")
            }
        }.value
    }

    /// Fecha o app, troca pela versão nova (se for o caso) e abre de novo.
    private func relaunch(swapScript: (newApp: URL, dest: URL)?) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let dest = swapScript?.dest ?? appURL
        var lines = [
            "#!/bin/bash",
            "while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done",
        ]
        if let s = swapScript {
            lines += [
                "NEW='\(s.newApp.path)'",
                "DEST='\(s.dest.path)'",
                "OLD=\"${DEST%.app}-antigo-$$.app\"",
                "if mv \"$DEST\" \"$OLD\"; then",
                "  if mv \"$NEW\" \"$DEST\"; then rm -rf \"$OLD\"; else mv \"$OLD\" \"$DEST\"; fi",
                "fi",
            ]
        }
        lines += [
            "sleep 0.5",
            "open '\(dest.path)'",
            "rm -f \"$0\"",
        ]
        let scriptURL = FileManager.default.temporaryDirectory.appendingPathComponent("turboclean-relaunch-\(pid).sh")
        do {
            try lines.joined(separator: "\n").write(to: scriptURL, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [scriptURL.path]
            try p.run()
        } catch {
            phase = .failed("Não consegui reabrir o app. Abra o TurboClean de novo pela pasta Aplicativos.")
            return
        }
        UserDefaults.standard.set(true, forKey: "justUpdated")
        SoundFX.shared.play(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { NSApp.terminate(nil) }
    }

    /// Abre um relato de problema no GitHub, já com a versão e o macOS preenchidos.
    func reportProblem() {
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let body = """
        **O que aconteceu?**


        **Em qual ferramenta?**


        ---
        TurboClean \(currentVersion) (build \(currentBuild)) · macOS \(os)
        """
        var c = URLComponents(string: "https://github.com/\(Self.repo)/issues/new")!
        c.queryItems = [
            URLQueryItem(name: "title", value: "Problema no TurboClean \(currentVersion)"),
            URLQueryItem(name: "body", value: body),
            URLQueryItem(name: "labels", value: "bug"),
        ]
        if let url = c.url { NSWorkspace.shared.open(url) }
    }
}

/// Download com barra de progresso.
final class Downloader: NSObject, URLSessionDownloadDelegate {
    private let progress: (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var finished = false

    private init(progress: @escaping (Double) -> Void) {
        self.progress = progress
    }

    static func download(_ url: URL, progress: @escaping (Double) -> Void) async throws -> URL {
        let d = Downloader(progress: progress)
        let session = URLSession(configuration: .default, delegate: d, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { cont in
            d.continuation = cont
            session.downloadTask(with: url).resume()
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        continuation?.resume(with: result)
        continuation = nil
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            finish(.failure(GeminiError(message: "o download falhou (erro \(status)).")))
            return
        }
        let name = downloadTask.originalRequest?.url?.lastPathComponent ?? "TurboClean.zip"
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            finish(.success(dest))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }
}

// MARK: - Faixa "Bora dar um upgrade!"

struct UpdateBanner: View {
    let theme: Theme
    @ObservedObject private var updater = UpdateManager.shared
    @State private var pulse = false

    var body: some View {
        if updater.updateAvailable {
            Button {
                SoundFX.shared.play(.click)
                updater.showSheet = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 24, weight: .bold))
                        .scaleEffect(pulse ? 1.12 : 0.95)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("ATUALIZAÇÃO DISPONÍVEL · v\(updater.latest?.version ?? "")")
                            .font(.mono(9, .black))
                            .opacity(0.8)
                        Text("Bora dar um upgrade!")
                            .font(.mono(16, .black))
                    }
                    Image(systemName: "chevron.right.2").font(.system(size: 14, weight: .black))
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .foregroundColor(theme.background)
                .background(
                    Capsule().fill(LinearGradient(colors: [theme.secondary, theme.primary], startPoint: .leading, endPoint: .trailing))
                )
                .overlay(Capsule().stroke(Color.white.opacity(0.5), lineWidth: 1))
                .shadow(color: theme.secondary.opacity(pulse ? 0.9 : 0.4), radius: pulse ? 16 : 8)
            }
            .buttonStyle(.plain)
            .help("Tem versão nova do TurboClean. Clique para atualizar.")
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
            }
        }
    }
}

// MARK: - Janela do upgrade

struct UpdateSheet: View {
    let theme: Theme
    @ObservedObject private var updater = UpdateManager.shared

    var body: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
                .onTapGesture { if !busy { updater.showSheet = false } }
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "shippingbox.and.arrow.backward.fill")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundColor(theme.secondary)
                        .neonGlow(theme.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("BORA DAR UM UPGRADE!").font(.mono(22, .black)).foregroundColor(theme.text)
                        Text("v\(updater.currentVersion) (build \(updater.currentBuild))  →  v\(updater.latest?.version ?? "") (build \(updater.latest?.build ?? 0))")
                            .font(.mono(12, .bold)).foregroundColor(theme.primary)
                    }
                }
                if let notes = updater.latest?.notes, !notes.isEmpty {
                    Text("O QUE TEM DE NOVO").font(.mono(10, .bold)).foregroundColor(theme.dim)
                    ScrollView {
                        Text(AIText.attributed(notes))
                            .font(.system(size: 13, design: .rounded))
                            .foregroundColor(theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 220)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.background.opacity(0.7)))
                }
                switch updater.phase {
                case .downloading(let p):
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Baixando da nuvem… \(Int(p * 100))%").font(.mono(12, .bold)).foregroundColor(theme.text)
                        NeonProgressBar(theme: theme, value: p)
                    }
                case .installing:
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Instalando. O app vai fechar e abrir sozinho já na versão nova.").font(.mono(12, .bold)).foregroundColor(theme.text)
                    }
                case .failed(let msg):
                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                        .font(.mono(11, .bold)).foregroundColor(theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                default:
                    EmptyView()
                }
                HStack(spacing: 12) {
                    Button {
                        updater.install()
                    } label: {
                        Label("Bora dar um upgrade!", systemImage: "bolt.fill")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy)
                    Button("Depois") { updater.showSheet = false }
                        .buttonStyle(NeonButtonStyle(color: theme.dim))
                        .disabled(busy)
                }
                Text("Seus ajustes, histórico, conquistas e a chave do Gemini continuam do jeito que estão.")
                    .font(.mono(10)).foregroundColor(theme.dim)
            }
            .padding(28)
            .frame(width: 560)
            .neonPanel(theme, color: theme.secondary)
        }
    }

    private var busy: Bool {
        switch updater.phase {
        case .downloading, .installing: return true
        default: return false
        }
    }
}

// MARK: - Ajustes de atualização

struct UpdateSettingsPanel: View {
    let theme: Theme
    @ObservedObject private var updater = UpdateManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: updater.updateAvailable ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(updater.updateAvailable ? theme.secondary : theme.primary)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Você está na versão \(updater.currentVersion) (build \(updater.currentBuild))")
                        .font(.mono(13, .bold)).foregroundColor(theme.text)
                    Text(statusText).font(.mono(10)).foregroundColor(theme.dim)
                }
                Spacer()
                if updater.updateAvailable {
                    UpdateBanner(theme: theme)
                } else {
                    Button {
                        Task { await updater.check(manual: true) }
                    } label: {
                        Label("Procurar agora", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary))
                    .disabled(updater.phase == .checking)
                }
            }
            Toggle(isOn: $updater.autoCheck) {
                Label("Procurar versão nova ao abrir e a cada 6 horas", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.mono(12)).foregroundColor(theme.text)
            }
            .toggleStyle(.switch)
            HStack(spacing: 10) {
                Button {
                    updater.reportProblem()
                } label: {
                    Label("Relatar um problema", systemImage: "ant.fill")
                }
                .buttonStyle(NeonButtonStyle(color: theme.accent))
                HelpButton(theme: theme, text: "A cada 14 dias uma revisão automática confere falhas, corrige e publica uma versão nova. Se algo der errado, clique em Relatar um problema: abre uma página do GitHub já com a versão preenchida, e a próxima revisão lê o seu relato. A página é pública, então não escreva senhas nem dados pessoais.")
            }
        }
    }

    private var statusText: String {
        switch updater.phase {
        case .checking: return "Procurando…"
        case .upToDate: return "Tudo em dia. Última conferida: \(updater.lastCheck.map(formatDate) ?? "agora")."
        case .available: return "Tem versão nova esperando."
        case .failed(let m): return m
        default: return updater.lastCheck.map { "Última conferida: \(formatDate($0))." } ?? "Ainda não conferi hoje."
        }
    }
}
