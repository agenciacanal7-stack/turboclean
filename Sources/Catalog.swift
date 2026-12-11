import Foundation

/// Como um item é removido.
enum RemovalMode: Sendable {
    /// Apaga de vez (usado só para arquivos que o Mac recria sozinho, e para esvaziar a Lixeira).
    case deletePermanently
    /// Envia para a Lixeira (dá para recuperar).
    case moveToTrash
}

/// De onde vêm os itens de uma categoria.
enum Source: Sendable {
    /// Cada item dentro desta pasta vira um item da lista.
    case childrenOf(URL)
    /// A própria pasta vira um item da lista.
    case itself(URL, name: String, bundleIDs: [String])
    /// Procura, dentro desta pasta e subpastas, arquivos com estes nomes exatos (ex.: .DS_Store).
    case matching(URL, names: Set<String>)
}

struct CategoryDefinition: Sendable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let sources: [Source]
    let removal: RemovalMode
    /// Se verdadeiro, apaga o conteúdo das pastas mas mantém a pasta em si (mais seguro para apps).
    let keepFolders: Bool
    let selectedByDefault: Bool
    let hideWhenEmpty: Bool
    /// Nomes (em minúsculas) que nunca são tocados.
    let excludedNames: Set<String>
    /// Prefixos (em minúsculas) que nunca são tocados.
    let excludedPrefixes: [String]
    /// Só inclui itens mais antigos que isso (em dias).
    let minAgeDays: Int?
    /// Só inclui arquivos com estas extensões (em minúsculas).
    let allowedExtensions: Set<String>?
}

enum CategoryCatalog {
    static let appBundleID = "com.turboclean.app"

    /// Caches de navegadores: (nome amigável, caminho dentro de ~/Library/Caches, bundle IDs).
    static let browsers: [(name: String, path: String, bundleIDs: [String])] = [
        ("Safari", "com.apple.Safari", ["com.apple.safari"]),
        ("Google Chrome", "Google/Chrome", ["com.google.chrome"]),
        ("Google Chrome", "com.google.Chrome", ["com.google.chrome"]),
        ("Firefox", "Firefox", ["org.mozilla.firefox"]),
        ("Firefox", "org.mozilla.firefox", ["org.mozilla.firefox"]),
        ("Microsoft Edge", "Microsoft Edge", ["com.microsoft.edgemac"]),
        ("Microsoft Edge", "com.microsoft.edgemac", ["com.microsoft.edgemac"]),
        ("Brave", "BraveSoftware/Brave-Browser", ["com.brave.browser"]),
        ("Brave", "com.brave.Browser", ["com.brave.browser"]),
        ("Opera", "com.operasoftware.Opera", ["com.operasoftware.opera"]),
        ("Vivaldi", "com.vivaldi.Vivaldi", ["com.vivaldi.vivaldi"]),
        ("Arc", "company.thebrowser.Browser", ["company.thebrowser.browser"]),
        ("Arc", "Arc", ["company.thebrowser.browser"]),
    ]

    /// Caches que nunca devem ser apagados (iCloud, downloads em andamento, Buscar, etc.).
    static let protectedCacheNames: Set<String> = [
        "com.apple.bird", "cloudkit", "com.apple.cloudkit", "familycircle",
        "com.apple.containermanagerd", "com.apple.homed", "com.apple.akd",
        "com.apple.ap.adprivacyd", "com.apple.nsurlsessiond", "com.apple.appstore",
        "com.apple.appstoreagent", "com.apple.softwareupdate", "com.apple.passd",
        "com.apple.findmy.fmipcore", "com.apple.icloud.fmfd", appBundleID,
    ]
    static let protectedCachePrefixes: [String] = ["com.apple.cloud", "com.apple.icloud", "com.apple.bird"]

    static func all(for volume: VolumeInfo?) -> [CategoryDefinition] {
        guard let volume = volume, !volume.isRoot else { return internalDisk() }
        return external(volume)
    }

    /// Disco externo: só a Lixeira daquele disco e os arquivos .DS_Store que o Mac espalha.
    static func external(_ volume: VolumeInfo) -> [CategoryDefinition] {
        let uid = String(getuid())
        let trashes = volume.url.appendingPathComponent(".Trashes", isDirectory: true).appendingPathComponent(uid, isDirectory: true)
        return [
            CategoryDefinition(
                id: "voltrash",
                title: "Lixeira deste disco",
                detail: "Arquivos apagados deste disco que ainda ocupam espaço nele.",
                symbol: "trash",
                sources: [.childrenOf(trashes)],
                removal: .deletePermanently,
                keepFolders: false,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: nil
            ),
            CategoryDefinition(
                id: "dsstore",
                title: "Arquivos .DS_Store",
                detail: "Arquivinhos invisíveis que o Finder cria em cada pasta para lembrar a posição dos ícones. O Mac recria se precisar.",
                symbol: "eye.slash",
                sources: [.matching(volume.url, names: [".DS_Store"])],
                removal: .deletePermanently,
                keepFolders: false,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: nil
            ),
        ]
    }

    static func internalDisk() -> [CategoryDefinition] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let caches = library.appendingPathComponent("Caches", isDirectory: true)
        let developer = library.appendingPathComponent("Developer", isDirectory: true)
        let xcode = developer.appendingPathComponent("Xcode", isDirectory: true)

        let browserSources: [Source] = browsers.map {
            .itself(caches.appendingPathComponent($0.path, isDirectory: true), name: $0.name, bundleIDs: $0.bundleIDs)
        }
        // Pastas de navegador ficam fora da categoria "Cache de aplicativos" para não contar duas vezes.
        let browserTopFolders = Set(browsers.map { String($0.path.split(separator: "/").first ?? "").lowercased() })

        return [
            CategoryDefinition(
                id: "browsers",
                title: "Cache dos navegadores",
                detail: "Cópias de páginas e imagens guardadas pelo Safari, Chrome, Firefox, Edge e outros. São baixadas de novo quando precisar. Seus favoritos, senhas e histórico não são tocados.",
                symbol: "globe",
                sources: browserSources,
                removal: .deletePermanently,
                keepFolders: true,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: nil
            ),
            CategoryDefinition(
                id: "appcaches",
                title: "Cache de aplicativos",
                detail: "Arquivos temporários que os apps guardam para abrir mais rápido. Cada app recria o que precisar.",
                symbol: "square.stack.3d.up",
                sources: [.childrenOf(caches)],
                removal: .deletePermanently,
                keepFolders: true,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: protectedCacheNames.union(browserTopFolders),
                excludedPrefixes: protectedCachePrefixes,
                minAgeDays: nil,
                allowedExtensions: nil
            ),
            CategoryDefinition(
                id: "logs",
                title: "Registros (logs) e relatórios de erro",
                detail: "Anotações que os apps fazem sobre o que aconteceu, inclusive relatórios de travamentos. Não são necessárias para nada funcionar.",
                symbol: "doc.text.magnifyingglass",
                sources: [.childrenOf(library.appendingPathComponent("Logs", isDirectory: true))],
                removal: .deletePermanently,
                keepFolders: true,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: nil
            ),
            CategoryDefinition(
                id: "temp",
                title: "Arquivos temporários antigos",
                detail: "Sobras temporárias com mais de 3 dias. Os recentes ficam, porque podem estar em uso.",
                symbol: "clock.arrow.circlepath",
                sources: [.childrenOf(fm.temporaryDirectory)],
                removal: .deletePermanently,
                keepFolders: false,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [appBundleID],
                minAgeDays: 3,
                allowedExtensions: nil
            ),
            CategoryDefinition(
                id: "trash",
                title: "Lixeira",
                detail: "Arquivos que você já jogou fora. Esvaziar a Lixeira é definitivo.",
                symbol: "trash",
                sources: [.childrenOf(home.appendingPathComponent(".Trash", isDirectory: true))],
                removal: .deletePermanently,
                keepFolders: false,
                selectedByDefault: true,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: nil
            ),
            CategoryDefinition(
                id: "installers",
                title: "Instaladores na pasta Downloads",
                detail: "Arquivos .dmg e .pkg usados para instalar programas. Depois de instalado, normalmente não servem mais. Vão para a Lixeira, então dá para recuperar.",
                symbol: "shippingbox",
                sources: [.childrenOf(home.appendingPathComponent("Downloads", isDirectory: true))],
                removal: .moveToTrash,
                keepFolders: false,
                selectedByDefault: false,
                hideWhenEmpty: false,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: ["dmg", "pkg", "mpkg"]
            ),
            CategoryDefinition(
                id: "developer",
                title: "Arquivos de programação (Xcode, npm)",
                detail: "Dados de compilação e caches de ferramentas de programação. São recriados quando necessário.",
                symbol: "hammer",
                sources: [
                    .childrenOf(xcode.appendingPathComponent("DerivedData", isDirectory: true)),
                    .childrenOf(xcode.appendingPathComponent("iOS DeviceSupport", isDirectory: true)),
                    .childrenOf(xcode.appendingPathComponent("watchOS DeviceSupport", isDirectory: true)),
                    .childrenOf(developer.appendingPathComponent("CoreSimulator/Caches", isDirectory: true)),
                    .itself(home.appendingPathComponent(".npm/_cacache", isDirectory: true), name: "Cache do npm", bundleIDs: []),
                ],
                removal: .deletePermanently,
                keepFolders: false,
                selectedByDefault: true,
                hideWhenEmpty: true,
                excludedNames: [],
                excludedPrefixes: [],
                minAgeDays: nil,
                allowedExtensions: nil
            ),
        ]
    }
}
