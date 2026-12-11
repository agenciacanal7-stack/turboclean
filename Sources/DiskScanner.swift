import Foundation
import AppKit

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
                    if let exts = def.allowedExtensions, !exts.contains(child.pathExtension.lowercased()) { continue }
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
                var count = 0
                for case let fileURL as URL in enumerator {
                    let name = fileURL.lastPathComponent
                    // Não entra nas pastas internas do sistema do disco.
                    if name == ".Spotlight-V100" || name == ".fseventsd" || name == ".Trashes" || name == ".DocumentRevisions-V100" || name == ".TemporaryItems" {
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
            }
        }

        items.sort { $0.size > $1.size }
        return CategoryResult(definition: def, items: items, needsPermission: needsPermission)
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
        guard path.hasPrefix(home + "/") || path.hasPrefix(temp + "/") || path.hasPrefix("/Volumes/") else { return false }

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
        if !isDSStore, forbidden.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return false }

        // Tem que estar exatamente onde a categoria permite.
        return def.sources.contains { source in
            switch source {
            case let .childrenOf(root):
                return parent == resolved(root)
            case let .itself(url, _, _):
                return parent == resolved(url.deletingLastPathComponent()) && name == url.lastPathComponent
            case let .matching(root, names):
                return names.contains(name) && path.hasPrefix(resolved(root) + "/")
            }
        }
    }

    static func resolved(_ url: URL) -> String {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    // MARK: - Remoção

    static func effectiveMode(for def: CategoryDefinition, safeMode: Bool) -> RemovalMode {
        if alwaysPermanent.contains(def.id) { return .deletePermanently }
        return safeMode ? .moveToTrash : def.removal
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
