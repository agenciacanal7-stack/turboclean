import Foundation
import AppKit
import CoreServices

struct CleanItem: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let name: String
    let subtitle: String
    let size: Int64
    /// O app dono deste cache está aberto agora.
    let inUse: Bool
}

struct CategoryResult: Identifiable, Sendable {
    let definition: CategoryDefinition
    var items: [CleanItem]
    var needsPermission: Bool
    var id: String { definition.id }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct RemovalOutcome: Sendable {
    let freed: Int64
    let failed: Bool
}

enum DiskScanner {
    private static let sizeKeys: [URLResourceKey] = [
        .isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
    ]

    /// Categorias que sempre apagam de vez, mesmo no modo seguro (mandar para a Lixeira não faria sentido).
    static let alwaysPermanent: Set<String> = ["trash", "voltrash", "dsstore"]

    // MARK: - Tamanho

    /// Espaço que um arquivo ou pasta ocupa no disco. Nunca segue atalhos (links simbólicos).
    static func allocatedSize(of url: URL) -> Int64 {
        let keySet = Set(sizeKeys)
        guard let values = try? url.resourceValues(forKeys: keySet) else { return 0 }
        if values.isSymbolicLink == true { return 0 }
        if values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: sizeKeys,
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let v = try? fileURL.resourceValues(forKeys: keySet),
                  v.isSymbolicLink != true,
                  v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    // MARK: - Análise

    static func scan(_ def: CategoryDefinition, runningBundleIDs: Set<String>, protected: [String]) -> CategoryResult {
        let fm = FileManager.default
        var items: [CleanItem] = []
        var seen = Set<String>()
        var needsPermission = false
        let cutoff = def.minAgeDays.map { Date().addingTimeInterval(-Double($0) * 86_400) }

        func isProtected(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            return protected.contains { path == $0 || path.hasPrefix($0 + "/") }
        }

        for source in def.sources {
            switch source {
            case let .itself(url, name, bundleIDs):
                guard fm.fileExists(atPath: url.path), !seen.contains(url.path), !isProtected(url) else { continue }
                do {
                    _ = try fm.contentsOfDirectory(atPath: url.path)
                } catch {
                    if isPermissionError(error) { needsPermission = true; continue }
                }
                let size = allocatedSize(of: url)
                guard size > 0 else { continue }
                seen.insert(url.path)
                let inUse = bundleIDs.contains { runningBundleIDs.contains($0.lowercased()) }
                items.append(CleanItem(
                    id: url.path, url: url, name: name,
                    subtitle: abbreviated(url), size: size, inUse: inUse
                ))

            case let .childrenOf(folder):
                guard fm.fileExists(atPath: folder.path) else { continue }
                let children: [URL]
                do {
                    children = try fm.contentsOfDirectory(
                        at: folder,
                        includingPropertiesForKeys: [.contentModificationDateKey],
                        options: []
                    )
                } catch {
                    if isPermissionError(error) { needsPermission = true }
                    continue
                }
                for child in children {
                    let lower = child.lastPathComponent.lowercased()
                    if def.excludedNames.contains(lower) { continue }
                    if def.excludedPrefixes.contains(where: { lower.hasPrefix($0) }) { continue }
                    if !def.includedPrefixes.isEmpty && !def.includedPrefixes.contains(where: { lower.hasPrefix($0) }) { continue }
                    if let exts = def.allowedExtensions, !exts.contains(child.pathExtension.lowercased()) { continue }
                    if def.blockedExtensions.contains(child.pathExtension.lowercased()) { continue }
                    if lower.hasPrefix(".") && def.filesOnly { continue }
                    if def.filesOnly {
                        let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                        if v?.isDirectory == true && v?.isPackage != true { continue }
                    }
                    if let cutoff = cutoff {
                        let date = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
                        if date > cutoff { continue }
                    }
                    guard !seen.contains(child.path), !isProtected(child) else { continue }
                    let size = allocatedSize(of: child)
                    guard size > 0 else { continue }
                    seen.insert(child.path)
                    items.append(CleanItem(
                        id: child.path, url: child, name: friendlyName(for: child),
                        subtitle: abbreviated(child), size: size,
                        inUse: runningBundleIDs.contains(lower)
                    ))
                }

            case let .matching(root, names):
                guard let enumerator = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: sizeKeys,
                    options: [.skipsPackageDescendants],
                    errorHandler: { _, _ in true }
                ) else { continue }
                let skipDirs: Set<String> = [
                    ".Spotlight-V100", ".fseventsd", ".Trashes", ".DocumentRevisions-V100", ".TemporaryItems",
                    ".Trash", "node_modules", ".git", ".venv", "venv", "Pods", ".build",
                    ".ollama", ".cache", ".npm", ".cargo", ".gradle",
                ]
                var count = 0
                for case let fileURL as URL in enumerator {
                    let name = fileURL.lastPathComponent
                    // Não entra nas pastas internas do sistema do disco, pastas pesadas de dev nem em ~/Library.
                    if skipDirs.contains(name) || (def.id == "dsstore" && name == "Library") {
                        enumerator.skipDescendants()
                        continue
                    }
                    guard names.contains(name), !isProtected(fileURL) else { continue }
                    guard let v = try? fileURL.resourceValues(forKeys: Set(sizeKeys)), v.isRegularFile == true, v.isSymbolicLink != true else { continue }
                    let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                    guard size > 0 else { continue }
                    items.append(CleanItem(
                        id: fileURL.path, url: fileURL, name: fileURL.deletingLastPathComponent().lastPathComponent + "/" + name,
                        subtitle: abbreviated(fileURL), size: size, inUse: false
                    ))
                    count += 1
                    if count > 50_000 { break }
                }

            case let .foldersNamed(root, names, maxDepth):
                guard fm.fileExists(atPath: root.path) else { continue }
                let rootDepth = root.standardizedFileURL.pathComponents.count
                guard let enumerator = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: [.skipsPackageDescendants],
                    errorHandler: { _, _ in true }
                ) else { continue }
                for case let dirURL as URL in enumerator {
                    let depth = dirURL.standardizedFileURL.pathComponents.count - rootDepth
                    if depth == 1 {
                        let top = dirURL.lastPathComponent.lowercased()
                        if def.excludedPrefixes.contains(where: { top.hasPrefix($0) }) || def.excludedNames.contains(top) {
                            enumerator.skipDescendants()
                            continue
                        }
                    }
                    if depth >= maxDepth { enumerator.skipDescendants() }
                    guard nameMatches(dirURL.lastPathComponent, names) else { continue }
                    guard let v = try? dirURL.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                          v.isDirectory == true, v.isSymbolicLink != true else { continue }
                    enumerator.skipDescendants()
                    guard !seen.contains(dirURL.path), !isProtected(dirURL) else { continue }
                    let size = allocatedSize(of: dirURL)
                    guard size > 0 else { continue }
                    seen.insert(dirURL.path)
                    let relative = dirURL.pathComponents.dropFirst(rootDepth)
                    let appName = relative.first ?? dirURL.lastPathComponent
                    items.append(CleanItem(
                        id: dirURL.path, url: dirURL, name: "\(appName) · \(dirURL.lastPathComponent)",
                        subtitle: abbreviated(dirURL), size: size,
                        inUse: def.ownerBundleIDs.contains { runningBundleIDs.contains($0) }
                    ))
                }

            case let .finalCutRenders(root):
                for render in finalCutRenderFolders(in: root) where !seen.contains(render.path) {
                    let size = allocatedSize(of: render)
                    guard size > 0 else { continue }
                    seen.insert(render.path)
                    let library = render.pathComponents.first(where: { $0.hasSuffix(".fcpbundle") }) ?? "Final Cut"
                    items.append(CleanItem(
                        id: render.path, url: render,
                        name: "Final Cut · \((library as NSString).deletingPathExtension) · \(render.deletingLastPathComponent().lastPathComponent)",
                        subtitle: abbreviated(render), size: size,
                        inUse: def.ownerBundleIDs.contains { runningBundleIDs.contains($0) }
                    ))
                }

            case let .containerCaches(root):
                guard let apps = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: []) else {
                    needsPermission = true
                    continue
                }
                for app in apps {
                    let bundle = app.lastPathComponent.lowercased()
                    if def.excludedNames.contains(bundle) { continue }
                    if def.excludedPrefixes.contains(where: { bundle.hasPrefix($0) }) { continue }
                    let cacheURL = app.appendingPathComponent("Data/Library/Caches", isDirectory: true)
                    guard fm.fileExists(atPath: cacheURL.path), !seen.contains(cacheURL.path), !isProtected(cacheURL) else { continue }
                    let size = allocatedSize(of: cacheURL)
                    guard size > 512 * 1024 else { continue }
                    seen.insert(cacheURL.path)
                    items.append(CleanItem(
                        id: cacheURL.path, url: cacheURL, name: friendlyName(for: app),
                        subtitle: abbreviated(cacheURL), size: size,
                        inUse: runningBundleIDs.contains(bundle)
                    ))
                }

            case let .orphans(root):
                guard let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: []) else { continue }
                let installed = installedBundleIDs()
                let limit = Date().addingTimeInterval(-Double(def.minAgeDays ?? 30) * 86_400)
                for child in children {
                    guard let bundleID = orphanBundleID(child.lastPathComponent) else { continue }
                    if isInstalled(bundleID, installed: installed) || runningBundleIDs.contains(bundleID) { continue }
                    let modified = (try? child.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                    guard modified < limit else { continue }
                    guard !seen.contains(child.path), !isProtected(child) else { continue }
                    let size = allocatedSize(of: child)
                    guard size > 0 else { continue }
                    seen.insert(child.path)
                    items.append(CleanItem(
                        id: child.path, url: child, name: bundleID,
                        subtitle: "App não encontrado  •  \(abbreviated(child))", size: size, inUse: false
                    ))
                }

            case let .unusedApps(root, days):
                guard let apps = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                let limit = Date().addingTimeInterval(-Double(days) * 86_400)
                for app in apps where app.pathExtension.lowercased() == "app" {
                    guard let bundle = Bundle(url: app) else { continue }
                    let bundleID = (bundle.bundleIdentifier ?? "").lowercased()
                    if bundleID.hasPrefix("com.apple.") || bundleID == appBundleIDLower || bundleID.isEmpty { continue }
                    if app.lastPathComponent.lowercased().hasPrefix("install macos") { continue }
                    if runningBundleIDs.contains(bundleID) { continue }
                    guard let lastUsed = lastUsedDate(of: app) else { continue }
                    guard lastUsed < limit else { continue }
                    guard !seen.contains(app.path), !isProtected(app) else { continue }
                    let size = allocatedSize(of: app)
                    guard size > 0 else { continue }
                    seen.insert(app.path)
                    let daysAgo = Int(Date().timeIntervalSince(lastUsed) / 86_400)
                    items.append(CleanItem(
                        id: app.path, url: app, name: app.deletingPathExtension().lastPathComponent,
                        subtitle: "Último uso há \(daysAgo) dias  •  \(abbreviated(app))", size: size, inUse: false
                    ))
                }

            case let .oldFilesIn(root, days):
                guard fm.fileExists(atPath: root.path) else {
                    // Se não conseguiu acessar Messages/Attachments por falta de permissão, avisa.
                    if root.path.contains("/Library/Messages") {
                        do { _ = try fm.contentsOfDirectory(atPath: root.path) } catch {
                            if isPermissionError(error) { needsPermission = true }
                        }
                    }
                    continue
                }
                let limit = Date().addingTimeInterval(-Double(days) * 86_400)
                let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
                guard let enumerator = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: keys,
                    options: [.skipsPackageDescendants],
                    errorHandler: { _, err in
                        if isPermissionError(err) { needsPermission = true }
                        return true
                    }
                ) else { continue }
                for case let fileURL as URL in enumerator {
                    guard let v = try? fileURL.resourceValues(forKeys: Set(keys)),
                          v.isRegularFile == true, v.isSymbolicLink != true else { continue }
                    let modified = v.contentModificationDate ?? Date()
                    guard modified < limit else { continue }
                    let size = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                    guard size > 64 * 1024, !seen.contains(fileURL.path), !isProtected(fileURL) else { continue }
                    seen.insert(fileURL.path)
                    items.append(CleanItem(
                        id: fileURL.path, url: fileURL, name: fileURL.lastPathComponent,
                        subtitle: abbreviated(fileURL), size: size, inUse: false
                    ))
                }

            case let .emptyFoldersIn(root):
                guard fm.fileExists(atPath: root.path) else { continue }
                guard let enumerator = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey],
                    options: [.skipsPackageDescendants, .skipsHiddenFiles],
                    errorHandler: { _, _ in true }
                ) else { continue }
                for case let dirURL as URL in enumerator {
                    guard let v = try? dirURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]),
                          v.isDirectory == true, v.isPackage != true, v.isSymbolicLink != true else { continue }
                    let children = (try? fm.contentsOfDirectory(atPath: dirURL.path)) ?? ["?"]
                    let meaningful = children.filter { $0 != ".DS_Store" }
                    if meaningful.isEmpty, !seen.contains(dirURL.path), !isProtected(dirURL) {
                        seen.insert(dirURL.path)
                        items.append(CleanItem(
                            id: dirURL.path, url: dirURL, name: dirURL.lastPathComponent,
                            subtitle: "Pasta vazia  •  \(abbreviated(dirURL))", size: 4096, inUse: false
                        ))
                    }
                }
            }
        }

        items.sort { $0.size > $1.size }
        return CategoryResult(definition: def, items: items, needsPermission: needsPermission)
    }

    /// Nome exato, ou "*sufixo" para terminar com o sufixo (nunca as Smart Previews do Lightroom).
    static func nameMatches(_ name: String, _ names: Set<String>) -> Bool {
        if names.contains(name) { return true }
        if name.hasSuffix("Smart Previews.lrdata") { return false }
        return names.contains { $0.hasPrefix("*") && name.hasSuffix(String($0.dropFirst())) }
    }

    /// Acha as pastas "Render Files" dentro das bibliotecas .fcpbundle (até 3 níveis abaixo da pasta).
    static func finalCutRenderFolders(in root: URL) -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return [] }
        var bundles: [URL] = []
        let rootDepth = root.standardizedFileURL.pathComponents.count
        if let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsPackageDescendants, .skipsHiddenFiles], errorHandler: { _, _ in true }) {
            for case let url as URL in e {
                if url.standardizedFileURL.pathComponents.count - rootDepth >= 3 { e.skipDescendants() }
                if url.pathExtension.lowercased() == "fcpbundle" { bundles.append(url) }
            }
        }
        var renders: [URL] = []
        for bundle in bundles {
            let bDepth = bundle.standardizedFileURL.pathComponents.count
            guard let e = fm.enumerator(at: bundle, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [], errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in e {
                if url.standardizedFileURL.pathComponents.count - bDepth >= 3 { e.skipDescendants() }
                if url.lastPathComponent == "Render Files" {
                    e.skipDescendants()
                    if let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), v.isDirectory == true, v.isSymbolicLink != true {
                        renders.append(url)
                    }
                }
            }
        }
        return renders
    }

    // MARK: - Segurança

    /// Verificação final antes de qualquer remoção. Se algo parecer estranho, não apaga.
    static func isSafeToRemove(_ item: CleanItem, definition def: CategoryDefinition, protected: [String]) -> Bool {
        let fm = FileManager.default
        let name = item.url.lastPathComponent
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { return false }

        // Resolve a pasta onde o item está (ex.: /var -> /private/var), mas nunca o item em si.
        let parent = resolved(item.url.standardizedFileURL.deletingLastPathComponent())
        let path = parent + "/" + name
        guard parent.count > 1, !path.contains("/../") else { return false }

        let home = resolved(fm.homeDirectoryForCurrentUser)
        let temp = resolved(fm.temporaryDirectory)
        let inApplications = path.hasPrefix("/Applications/") && def.allowSensitiveRoots
        guard path.hasPrefix(home + "/") || path.hasPrefix(temp + "/") || path.hasPrefix("/Volumes/") || inApplications else { return false }
        // Nunca o próprio TurboClean, nunca apps da Apple.
        if path.hasSuffix("/TurboClean.app") { return false }

        // Pastas protegidas pelo usuário.
        if protected.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }

        // Pastas pessoais e de sistema que nunca são tocadas, nem por engano.
        let forbidden = [
            "/Documents", "/Desktop", "/Pictures", "/Movies", "/Music",
            "/Library/Mobile Documents", "/Library/Application Support", "/Library/Mail",
            "/Library/Messages", "/Library/Photos", "/Library/Keychains", "/Library/Preferences",
            "/Library/Containers", "/Library/Group Containers",
        ].map { home + $0 }
        let isDSStore = def.id == "dsstore" && name == ".DS_Store"
        if !isDSStore, !def.allowSensitiveRoots, forbidden.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }
        // Mesmo com permissão especial, chaves, preferências, fotos, e-mails e mensagens nunca.
        let neverEver = ["/Library/Keychains", "/Library/Preferences", "/Library/Mail", "/Library/Messages", "/Library/Photos", "/Library/Mobile Documents", "/Documents", "/Desktop", "/Pictures", "/Movies", "/Music"].map { home + $0 }
        if neverEver.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            let capCutCacheNames: Set<String> = ["Cache", "GPUCache", "Code Cache", "Draft Cache", "videoCache", "Effect Cache"]
            let creativeOK = def.id == "creative" && (
                (path.hasPrefix(home + "/Pictures/") && name.hasSuffix(" Previews.lrdata") && !name.hasSuffix("Smart Previews.lrdata")) ||
                (path.hasPrefix(home + "/Movies/") && name == "Render Files" && path.contains(".fcpbundle/")) ||
                path.hasPrefix(home + "/Movies/CacheClip/") ||
                path.hasPrefix(home + "/Movies/.gallery/") ||
                (path.hasPrefix(home + "/Movies/CapCut/") && capCutCacheNames.contains(name))
            )
            let dsStoreUserFolderOK = isDSStore && (
                path.hasPrefix(home + "/Documents/") ||
                path.hasPrefix(home + "/Desktop/") ||
                path.hasPrefix(home + "/Pictures/") ||
                path.hasPrefix(home + "/Movies/") ||
                path.hasPrefix(home + "/Music/")
            )
            let attachmentsOK = def.id == "messageattachments" && (
                path.hasPrefix(home + "/Library/Messages/Attachments/") ||
                path.hasPrefix(home + "/Library/Containers/com.apple.mail/Data/Library/Mail Downloads/")
            )
            let desktopInstallerOK = def.id == "installers" && parent == home + "/Desktop" && ["dmg", "pkg", "mpkg", "iso", "ipsw", "xip"].contains(item.url.pathExtension.lowercased())
            let emptyFolderOK = def.id == "emptyfolders" && (path.hasPrefix(home + "/Desktop/") || path.hasPrefix(home + "/Downloads/")) && (((try? fm.contentsOfDirectory(atPath: path)) ?? ["?"]).filter { $0 != ".DS_Store" }.isEmpty)
            if !creativeOK && !dsStoreUserFolderOK && !attachmentsOK && !desktopInstallerOK && !emptyFolderOK { return false }
        }

        // Tem que estar exatamente onde a categoria permite.
        return def.sources.contains { source in
            switch source {
            case let .childrenOf(root):
                return parent == resolved(root)
            case let .itself(url, _, _):
                return parent == resolved(url.deletingLastPathComponent()) && name == url.lastPathComponent
            case let .matching(root, names):
                return names.contains(name) && path.hasPrefix(resolved(root) + "/")
            case let .foldersNamed(root, names, _):
                return nameMatches(name, names) && path.hasPrefix(resolved(root) + "/")
            case let .finalCutRenders(root):
                return name == "Render Files" && path.hasPrefix(resolved(root) + "/") && path.contains(".fcpbundle/")
            case let .containerCaches(root):
                // .../Containers/<app>/Data/Library/Caches
                let lib = (parent as NSString).deletingLastPathComponent
                let data = (lib as NSString).deletingLastPathComponent
                let appDir = (data as NSString).deletingLastPathComponent
                return name == "Caches" && (parent as NSString).lastPathComponent == "Library"
                    && (lib as NSString).lastPathComponent == "Data"
                    && (appDir as NSString).deletingLastPathComponent == resolved(root)
            case let .unusedApps(root, _):
                return parent == resolved(root) && name.lowercased().hasSuffix(".app")
            case let .orphans(root):
                guard parent == resolved(root), let bundleID = orphanBundleID(name) else { return false }
                return !isInstalled(bundleID, installed: installedBundleIDs())
            case let .oldFilesIn(root, _):
                return path.hasPrefix(resolved(root) + "/")
            case let .emptyFoldersIn(root):
                return path.hasPrefix(resolved(root) + "/")
            }
        }
    }

    // MARK: - Restos órfãos

    /// "com.empresa.app" (ou "com.empresa.app.savedState") vira o identificador; o resto devolve nil.
    static func orphanBundleID(_ rawName: String) -> String? {
        var name = rawName.lowercased()
        for suffix in [".savedstate", ".binarycookies", ".plist"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        let parts = name.split(separator: ".")
        guard parts.count >= 3 else { return nil }
        let tlds: Set<String> = ["com", "org", "net", "io", "de", "br", "co", "app", "me", "uk", "fr", "jp", "us", "info", "dev", "tv", "ru", "cn", "ch", "nl", "se", "it", "es", "ca", "au"]
        guard tlds.contains(String(parts[0])) else { return nil }
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }) else { return nil }
        // Nunca coisas da Apple nem o próprio TurboClean.
        if name.hasPrefix("com.apple.") || name.hasPrefix("com.turboclean") || name.hasPrefix("group.") { return nil }
        return name
    }

    static func isInstalled(_ bundleID: String, installed: Set<String>) -> Bool {
        if installed.contains(bundleID) { return true }
        // Ajudantes e extensões: "com.empresa.app.helper" pertence ao "com.empresa.app".
        for id in installed where bundleID.hasPrefix(id + ".") || id.hasPrefix(bundleID + ".") { return true }
        // Mesmo fabricante e produto (3 primeiras partes): na dúvida, considera instalado.
        let key = bundleID.split(separator: ".").prefix(3).joined(separator: ".")
        if installed.contains(where: { $0.split(separator: ".").prefix(3).joined(separator: ".") == key }) { return true }
        // Pergunta ao macOS se ele conhece o app em qualquer lugar do disco.
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    private static let installedLock = NSLock()
    private static var installedCache: (date: Date, ids: Set<String>)?

    /// Identificadores de todos os apps instalados (pastas de apps, até 3 níveis).
    static func installedBundleIDs() -> Set<String> {
        installedLock.lock(); defer { installedLock.unlock() }
        if let cache = installedCache, Date().timeIntervalSince(cache.date) < 120 { return cache.ids }
        let fm = FileManager.default
        var ids: Set<String> = []
        let roots = ["/Applications", "/System/Applications", "/System/Library/CoreServices", fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path, "/Library/Application Support"]
        for root in roots {
            guard let en = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in en {
                if en.level > 3 { en.skipDescendants(); continue }
                if url.pathExtension.lowercased() == "app" {
                    en.skipDescendants()
                    if let id = Bundle(url: url)?.bundleIdentifier?.lowercased() { ids.insert(id) }
                }
            }
        }
        installedCache = (Date(), ids)
        return ids
    }

    static func resolved(_ url: URL) -> String {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    // MARK: - Remoção

    static func effectiveMode(for def: CategoryDefinition, safeMode: Bool) -> RemovalMode {
        if alwaysPermanent.contains(def.id) { return .deletePermanently }
        if def.removal == .moveToTrash { return .moveToTrash }
        if def.personal && safeMode { return .moveToTrash }
        return .deletePermanently
    }

    static func remove(_ item: CleanItem, definition def: CategoryDefinition, safeMode: Bool, protected: [String]) -> RemovalOutcome {
        guard isSafeToRemove(item, definition: def, protected: protected) else {
            return RemovalOutcome(freed: 0, failed: true)
        }
        let fm = FileManager.default
        let mode = effectiveMode(for: def, safeMode: safeMode)
        var failed = false

        func discard(_ url: URL) {
            do {
                if mode == .moveToTrash {
                    try fm.trashItem(at: url, resultingItemURL: nil)
                } else {
                    // removeItem apaga só o atalho, nunca o arquivo para onde ele aponta.
                    try fm.removeItem(at: url)
                }
            } catch {
                failed = true
            }
        }

        let isLink = (try? item.url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: item.url.path, isDirectory: &isDir)
        if def.keepFolders, !isLink, exists, isDir.boolValue {
            // Apaga o conteúdo, mas mantém a pasta (os apps continuam encontrando a pasta deles).
            let children = (try? fm.contentsOfDirectory(at: item.url, includingPropertiesForKeys: nil, options: [])) ?? []
            for child in children { discard(child) }
        } else {
            discard(item.url)
        }

        let stillThere = (try? item.url.checkResourceIsReachable()) == true
        let remaining = stillThere ? allocatedSize(of: item.url) : 0
        return RemovalOutcome(freed: max(0, item.size - remaining), failed: failed)
    }

    // MARK: - Ajudantes

    static func isPermissionError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileReadNoPermissionError { return true }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EPERM) || ns.code == Int(EACCES)) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain,
           underlying.code == Int(EPERM) || underlying.code == Int(EACCES) {
            return true
        }
        return false
    }

    static let appBundleIDLower = CategoryCatalog.appBundleID.lowercased()

    /// Data em que o app foi aberto pela última vez (Spotlight).
    static func lastUsedDate(of app: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, app as CFURL) else { return nil }
        if let date = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { return date }
        return nil
    }

    static func abbreviated(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }

    /// Troca nomes como "com.spotify.client" pelo nome do app ("Spotify"), quando possível.
    static func friendlyName(for url: URL) -> String {
        let name = url.lastPathComponent
        let parts = name.split(separator: ".")
        if parts.count >= 3, !name.contains(" "),
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
            let display = FileManager.default.displayName(atPath: appURL.path)
            return display.hasSuffix(".app") ? String(display.dropLast(4)) : display
        }
        return name
    }
}
