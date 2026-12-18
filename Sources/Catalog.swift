import Foundation

/// Como um item é removido.
enum RemovalMode: Sendable {
    /// Apaga de vez (arquivos que o Mac recria sozinho, e esvaziar a Lixeira).
    case deletePermanently
    /// Envia para a Lixeira (dá para recuperar).
    case moveToTrash
}

/// Seção onde o card aparece.
enum CategoryGroup: Sendable {
    /// Lixo de verdade: vem marcado.
    case safe
    /// Coisas suas que provavelmente não servem mais: você revisa.
    case review
}

/// De onde vêm os itens de uma categoria.
enum Source: Sendable {
    /// Cada item dentro desta pasta vira um item da lista.
    case childrenOf(URL)
    /// A própria pasta vira um item da lista.
    case itself(URL, name: String, bundleIDs: [String])
    /// Procura, dentro desta pasta e subpastas, arquivos com estes nomes exatos (ex.: .DS_Store).
    case matching(URL, names: Set<String>)
    /// Procura pastas com estes nomes (ex.: "Code Cache") até certa profundidade.
    case foldersNamed(URL, names: Set<String>, maxDepth: Int)
    /// Para cada app em ~/Library/Containers, a pasta Data/Library/Caches dele.
    case containerCaches(URL)
    /// Apps (.app) nesta pasta que não são abertos há muitos dias.
    case unusedApps(URL, days: Int)
    /// Pastas "Render Files" dentro das bibliotecas do Final Cut (.fcpbundle) nesta pasta.
    case finalCutRenders(URL)
    /// Restos de apps apagados: pastas com nome de "identidade de app" (com.empresa.app) cujo app não existe mais.
    case orphans(URL)
    /// Arquivos soltos com mais de N dias dentro desta pasta e subpastas (ex.: anexos do Mensagens/Mail).
    case oldFilesIn(URL, days: Int)
    /// Pastas completamente vazias dentro desta pasta.
    case emptyFoldersIn(URL)
}

struct CategoryDefinition: Sendable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let sources: [Source]
    let removal: RemovalMode
    let group: CategoryGroup
    /// Conteúdo pessoal (ex.: mídias do WhatsApp): no modo seguro vai para a Lixeira.
    let personal: Bool
    /// Apaga o conteúdo das pastas mas mantém a pasta (mais seguro para apps).
    let keepFolders: Bool
    let selectedByDefault: Bool
    let hideWhenEmpty: Bool
    /// Permite pastas que normalmente são bloqueadas (Containers, Application Support, Applications),
    /// sempre presas às fontes exatas desta categoria.
    let allowSensitiveRoots: Bool
    /// Nomes (em minúsculas) que nunca são tocados.
    let excludedNames: Set<String>
    /// Prefixos (em minúsculas) que nunca são tocados.
    let excludedPrefixes: [String]
    /// Só inclui itens cujo nome começa com um destes (em minúsculas).
    let includedPrefixes: [String]
    /// Só inclui itens mais antigos que isso (em dias).
    let minAgeDays: Int?
    /// Só inclui arquivos com estas extensões (em minúsculas).
    let allowedExtensions: Set<String>?
    /// Apps cujo cache está nesta categoria (para avisar "app aberto").
    let ownerBundleIDs: [String]
    /// Extensões (minúsculas) que esta categoria ignora (já são de outro card).
    let blockedExtensions: Set<String>
    /// Só arquivos soltos, nunca pastas.
    let filesOnly: Bool

    init(
        id: String, title: String, detail: String, symbol: String, sources: [Source],
        removal: RemovalMode = .deletePermanently, group: CategoryGroup = .safe, personal: Bool = false,
        keepFolders: Bool = false, selectedByDefault: Bool = true, hideWhenEmpty: Bool = false,
        allowSensitiveRoots: Bool = false, excludedNames: Set<String> = [], excludedPrefixes: [String] = [],
        includedPrefixes: [String] = [], minAgeDays: Int? = nil, allowedExtensions: Set<String>? = nil,
        ownerBundleIDs: [String] = [], blockedExtensions: Set<String> = [], filesOnly: Bool = false
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.sources = sources
        self.removal = removal
        self.group = group
        self.personal = personal
        self.keepFolders = keepFolders
        self.selectedByDefault = selectedByDefault
        self.hideWhenEmpty = hideWhenEmpty
        self.allowSensitiveRoots = allowSensitiveRoots
        self.excludedNames = excludedNames
        self.excludedPrefixes = excludedPrefixes
        self.includedPrefixes = includedPrefixes
        self.minAgeDays = minAgeDays
        self.allowedExtensions = allowedExtensions
        self.ownerBundleIDs = ownerBundleIDs
        self.blockedExtensions = blockedExtensions
        self.filesOnly = filesOnly
    }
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

    static let whatsAppBundleIDs = ["net.whatsapp.whatsapp", "desktop.whatsapp", "whatsapp"]
    static let telegramBundleIDs = ["ru.keepcoder.telegram", "org.telegram.desktop", "com.tdesktop.telegram"]

    /// Pastas de cache que apps feitos em Chromium/Electron (Chrome, Slack, Discord, VS Code, Teams, Spotify…)
    /// guardam dentro de Application Support.
    static let chromiumCacheFolders: Set<String> = [
        "Cache", "Code Cache", "GPUCache", "CacheStorage", "ShaderCache", "GrShaderCache",
        "DawnCache", "DawnGraphiteCache", "DawnWebGPUCache", "Media Cache", "Application Cache",
        "Crashpad",
    ]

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
                sources: [.childrenOf(trashes)]
            ),
            CategoryDefinition(
                id: "dsstore",
                title: "Arquivos .DS_Store",
                detail: "Arquivinhos invisíveis que o Finder cria em cada pasta. O Mac recria se precisar.",
                symbol: "eye.slash",
                sources: [.matching(volume.url, names: [".DS_Store"])]
            ),
        ]
    }

    static func internalDisk() -> [CategoryDefinition] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let caches = library.appendingPathComponent("Caches", isDirectory: true)
        let appSupport = library.appendingPathComponent("Application Support", isDirectory: true)
        let containers = library.appendingPathComponent("Containers", isDirectory: true)
        let groupContainers = library.appendingPathComponent("Group Containers", isDirectory: true)
        let developer = library.appendingPathComponent("Developer", isDirectory: true)
        let xcode = developer.appendingPathComponent("Xcode", isDirectory: true)
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)

        let browserSources: [Source] = browsers.map {
            .itself(caches.appendingPathComponent($0.path, isDirectory: true), name: $0.name, bundleIDs: $0.bundleIDs)
        }
        let browserTopFolders = Set(browsers.map { String($0.path.split(separator: "/").first ?? "").lowercased() })

        let waGroup = groupContainers.appendingPathComponent("group.net.whatsapp.WhatsApp.shared", isDirectory: true)
        let telegramGroup = groupContainers.appendingPathComponent("6N38VWS5BX.ru.keepcoder.Telegram/stable", isDirectory: true)

        let devCacheNames: Set<String> = [
            "homebrew", "org.swift.swiftpm", "cocoapods", "go-build", "pip", "uv", "yarn", "pnpm",
            "ms-playwright", "com.apple.dt.xcode",
        ]
        let creativeCacheNames: Set<String> = [
            "adobe", "com.apple.finalcut",
        ]
        let systemCacheNames: Set<String> = [
            "com.apple.quicklook.thumbnailcache", "com.apple.iconservices.store",
            "com.apple.fontregistry", "com.apple.helpd",
        ]

        return [
            // MARK: Limpeza segura (lixo de verdade)
            CategoryDefinition(
                id: "browsers",
                title: "Cache dos navegadores",
                detail: "Cópias de páginas e imagens do Safari, Chrome, Firefox, Edge e outros. Favoritos, senhas e histórico não são tocados.",
                symbol: "globe",
                sources: browserSources,
                keepFolders: true
            ),
            CategoryDefinition(
                id: "appcaches",
                title: "Cache de aplicativos",
                detail: "Arquivos temporários que os apps guardam para abrir mais rápido. Cada app recria o que precisar.",
                symbol: "square.stack.3d.up",
                sources: [.childrenOf(caches)],
                keepFolders: true,
                excludedNames: protectedCacheNames.union(browserTopFolders).union(devCacheNames).union(systemCacheNames).union(creativeCacheNames),
                excludedPrefixes: protectedCachePrefixes
            ),
            CategoryDefinition(
                id: "sandboxcaches",
                title: "Cache de apps da App Store",
                detail: "Os apps da App Store e da Apple (Mail, Mensagens, Música, Notas…) guardam o cache num lugar escondido. Só o cache é apagado, nunca seus dados.",
                symbol: "app.badge",
                sources: [.containerCaches(containers)],
                keepFolders: true,
                allowSensitiveRoots: true,
                excludedNames: protectedCacheNames.union(["net.whatsapp.whatsapp", "desktop.whatsapp", "ru.keepcoder.telegram", "com.apple.imovieapp"]),
                excludedPrefixes: protectedCachePrefixes
            ),
            CategoryDefinition(
                id: "chromiumcaches",
                title: "Cache interno de apps (Chrome, Slack, Discord, VS Code…)",
                detail: "Apps feitos com tecnologia de navegador guardam caches gigantes dentro da pasta de suporte. São recriados quando o app abre.",
                symbol: "cpu",
                sources: [.foldersNamed(appSupport, names: chromiumCacheFolders, maxDepth: 5)],
                keepFolders: true,
                allowSensitiveRoots: true,
                excludedNames: ["cursor", "claude", "windsurf", "capcut", "whatsapp", "spotify", "steam", "telegram desktop"],
                excludedPrefixes: ["com.apple.", "mobilesync", "addressbook", "callhistory", "knowledge", "clouddocs", "icloud"]
            ),
            CategoryDefinition(
                id: "heavyapps",
                title: "Spotify, Steam, Zoom e Reuniões",
                detail: "Caches temporários de músicas, imagens de jogos e reuniões antigas. Suas contas e arquivos pessoais continuam intactos.",
                symbol: "play.tv.fill",
                sources: [
                    .itself(appSupport.appendingPathComponent("Spotify/PersistentCache", isDirectory: true), name: "Cache do Spotify", bundleIDs: ["com.spotify.client"]),
                    .itself(appSupport.appendingPathComponent("Steam/appcache", isDirectory: true), name: "Cache de apps do Steam", bundleIDs: ["com.valvesoftware.steam"]),
                    .itself(appSupport.appendingPathComponent("Steam/htmlcache", isDirectory: true), name: "Cache web do Steam", bundleIDs: ["com.valvesoftware.steam"]),
                    .itself(appSupport.appendingPathComponent("zoom.us/AutoUpdater", isDirectory: true), name: "Atualizador antigo do Zoom", bundleIDs: ["us.zoom.xos"]),
                    .foldersNamed(groupContainers.appendingPathComponent("UBF8T346G9.com.microsoft.teams", isDirectory: true), names: ["Cache", "Logs"], maxDepth: 4),
                ],
                keepFolders: true,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                ownerBundleIDs: ["com.spotify.client", "com.valvesoftware.steam", "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2"]
            ),
            CategoryDefinition(
                id: "systemcaches",
                title: "Miniaturas, Quick Look e Fontes",
                detail: "Pré-visualizações antigas de arquivos, ícones e cache de fontes do macOS. O sistema recria automaticamente o que precisar.",
                symbol: "photo.on.rectangle.angled",
                sources: [
                    .itself(caches.appendingPathComponent("com.apple.QuickLook.thumbnailcache", isDirectory: true), name: "Miniaturas do Quick Look", bundleIDs: []),
                    .itself(caches.appendingPathComponent("com.apple.iconservices.store", isDirectory: true), name: "Cache de ícones do sistema", bundleIDs: []),
                    .itself(caches.appendingPathComponent("com.apple.FontRegistry", isDirectory: true), name: "Cache de fontes", bundleIDs: []),
                    .itself(caches.appendingPathComponent("com.apple.helpd", isDirectory: true), name: "Cache da Ajuda do Mac", bundleIDs: []),
                ],
                keepFolders: true,
                hideWhenEmpty: true
            ),
            CategoryDefinition(
                id: "appstate",
                title: "Janelas salvas e caches de rede",
                detail: "Estados de janelas abertas e caches HTTP com mais de 14 dias. Não apaga logins importantes.",
                symbol: "macwindow",
                sources: [
                    .childrenOf(library.appendingPathComponent("Saved Application State", isDirectory: true)),
                    .childrenOf(library.appendingPathComponent("HTTPStorages", isDirectory: true)),
                ],
                hideWhenEmpty: true,
                excludedPrefixes: ["com.apple.", appBundleID],
                minAgeDays: 14
            ),
            CategoryDefinition(
                id: "logs",
                title: "Registros (logs) e relatórios de erro",
                detail: "Anotações que os apps fazem sobre o que aconteceu, inclusive relatórios de travamentos. Não fazem falta.",
                symbol: "doc.text.magnifyingglass",
                sources: [.childrenOf(library.appendingPathComponent("Logs", isDirectory: true))],
                keepFolders: true
            ),
            CategoryDefinition(
                id: "temp",
                title: "Arquivos temporários antigos",
                detail: "Sobras temporárias com mais de 3 dias. Os recentes ficam, porque podem estar em uso.",
                symbol: "clock.arrow.circlepath",
                sources: [.childrenOf(fm.temporaryDirectory)],
                excludedPrefixes: [appBundleID],
                minAgeDays: 3
            ),
            CategoryDefinition(
                id: "developer",
                title: "Programação, Homebrew & IA",
                detail: "Caches do Xcode, Homebrew, npm, pip, uv, Yarn, pnpm, CocoaPods, SwiftPM, Cargo e Gradle. São recriados quando você precisar.",
                symbol: "hammer.fill",
                sources: [
                    .childrenOf(xcode.appendingPathComponent("DerivedData", isDirectory: true)),
                    .childrenOf(xcode.appendingPathComponent("iOS DeviceSupport", isDirectory: true)),
                    .childrenOf(xcode.appendingPathComponent("watchOS DeviceSupport", isDirectory: true)),
                    .childrenOf(developer.appendingPathComponent("CoreSimulator/Caches", isDirectory: true)),
                    .itself(caches.appendingPathComponent("Homebrew", isDirectory: true), name: "Cache do Homebrew", bundleIDs: []),
                    .itself(caches.appendingPathComponent("org.swift.swiftpm", isDirectory: true), name: "Cache do SwiftPM", bundleIDs: []),
                    .itself(caches.appendingPathComponent("CocoaPods", isDirectory: true), name: "Cache do CocoaPods", bundleIDs: []),
                    .itself(caches.appendingPathComponent("go-build", isDirectory: true), name: "Cache de build Go", bundleIDs: []),
                    .itself(caches.appendingPathComponent("pip", isDirectory: true), name: "Cache do pip (Library)", bundleIDs: []),
                    .itself(caches.appendingPathComponent("Yarn", isDirectory: true), name: "Cache do Yarn", bundleIDs: []),
                    .itself(home.appendingPathComponent(".npm/_cacache", isDirectory: true), name: "Cache do npm", bundleIDs: []),
                    .itself(home.appendingPathComponent(".gradle/caches", isDirectory: true), name: "Cache do Gradle", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/pip", isDirectory: true), name: "Cache do pip (Python)", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/uv", isDirectory: true), name: "Cache do uv (Python)", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cargo/registry/cache", isDirectory: true), name: "Cache do Cargo (Rust)", bundleIDs: []),
                    .itself(home.appendingPathComponent(".bun/install/cache", isDirectory: true), name: "Cache do Bun", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/puppeteer", isDirectory: true), name: "Navegadores do Puppeteer", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/ms-playwright", isDirectory: true), name: "Navegadores do Playwright", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/prisma", isDirectory: true), name: "Cache do Prisma", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/electron", isDirectory: true), name: "Cache do Electron", bundleIDs: []),
                    .itself(library.appendingPathComponent("pnpm/store", isDirectory: true), name: "Store do pnpm", bundleIDs: []),
                    .itself(home.appendingPathComponent(".android/cache", isDirectory: true), name: "Cache do Android", bundleIDs: []),
                    .itself(library.appendingPathComponent("Caches/ms-playwright", isDirectory: true), name: "Navegadores do Playwright (Library)", bundleIDs: []),
                    .itself(caches.appendingPathComponent("com.apple.dt.Xcode", isDirectory: true), name: "Cache do Xcode", bundleIDs: ["com.apple.dt.xcode"]),
                    .itself(home.appendingPathComponent(".cache/go-build", isDirectory: true), name: "Cache Go (.cache)", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/yarn", isDirectory: true), name: "Cache Yarn (.cache)", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/typescript", isDirectory: true), name: "Cache do TypeScript", bundleIDs: []),
                    .itself(home.appendingPathComponent(".cache/node-gyp", isDirectory: true), name: "Cache do node-gyp", bundleIDs: []),
                    .childrenOf(xcode.appendingPathComponent("UserData/Previews", isDirectory: true)),
                    .childrenOf(xcode.appendingPathComponent("DocumentationCache", isDirectory: true)),
                ],
                keepFolders: true,
                hideWhenEmpty: true
            ),
            CategoryDefinition(
                id: "dsstore",
                title: "Arquivos .DS_Store invisíveis",
                detail: "Arquivinhos invisíveis de visualização que o Finder cria em cada pasta. O Mac recria se precisar.",
                symbol: "eye.slash",
                sources: [.matching(home, names: [".DS_Store"])],
                hideWhenEmpty: true
            ),
            CategoryDefinition(
                id: "trash",
                title: "Lixeira",
                detail: "Arquivos que você já jogou fora. Esvaziar a Lixeira é definitivo.",
                symbol: "trash",
                sources: [.childrenOf(home.appendingPathComponent(".Trash", isDirectory: true))]
            ),

            // MARK: Mensageiros
            CategoryDefinition(
                id: "whatsapp",
                title: "WhatsApp: fotos, vídeos e áudios recebidos",
                detail: "Tudo o que o WhatsApp do computador baixou das conversas. As mensagens continuam, e as mídias seguem no seu celular. Feche o WhatsApp antes.",
                symbol: "message.fill",
                sources: [
                    .itself(waGroup.appendingPathComponent("Message/Media", isDirectory: true), name: "Mídias das conversas", bundleIDs: whatsAppBundleIDs),
                    .itself(containers.appendingPathComponent("net.whatsapp.WhatsApp/Data/Library/Caches", isDirectory: true), name: "Cache do WhatsApp", bundleIDs: whatsAppBundleIDs),
                    .itself(containers.appendingPathComponent("desktop.WhatsApp/Data/Library/Caches", isDirectory: true), name: "Cache do WhatsApp (versão antiga)", bundleIDs: whatsAppBundleIDs),
                    .itself(appSupport.appendingPathComponent("WhatsApp/Cache", isDirectory: true), name: "Cache do WhatsApp (versão web)", bundleIDs: whatsAppBundleIDs),
                ],
                personal: true,
                keepFolders: true,
                allowSensitiveRoots: true,
                ownerBundleIDs: whatsAppBundleIDs
            ),
            CategoryDefinition(
                id: "telegram",
                title: "Telegram: mídias em cache",
                detail: "Fotos, vídeos e arquivos que o Telegram guardou. Ficam salvos na nuvem do Telegram e baixam de novo se você abrir.",
                symbol: "paperplane.fill",
                sources: [
                    .foldersNamed(telegramGroup, names: ["media"], maxDepth: 3),
                    .foldersNamed(appSupport.appendingPathComponent("Telegram Desktop", isDirectory: true), names: ["user_data", "cache"], maxDepth: 3),
                ],
                personal: true,
                keepFolders: true,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                ownerBundleIDs: telegramBundleIDs
            ),

            CategoryDefinition(
                id: "partialdownloads",
                title: "Downloads que não terminaram",
                detail: "Pedaços de downloads que pararam no meio (.crdownload, .part, .download) e estão parados há mais de 2 dias. Não servem para nada.",
                symbol: "icloud.slash.fill",
                sources: [.childrenOf(downloads)],
                hideWhenEmpty: true,
                minAgeDays: 2,
                allowedExtensions: ["crdownload", "part", "download", "opdownload", "partial"]
            ),

            // MARK: Revise antes
            CategoryDefinition(
                id: "creative",
                title: "Caches de criação",
                detail: "Render e prévias que Premiere, After Effects, Media Encoder, Final Cut e Lightroom criam para ir mais rápido. Seus projetos e fotos não são tocados: os programas recriam tudo quando precisarem. Feche os programas antes.",
                symbol: "paintbrush.pointed.fill",
                sources: [
                    .childrenOf(appSupport.appendingPathComponent("Adobe/Common/Media Cache Files", isDirectory: true)),
                    .childrenOf(appSupport.appendingPathComponent("Adobe/Common/Media Cache", isDirectory: true)),
                    .childrenOf(appSupport.appendingPathComponent("Adobe/Common/Peak Files", isDirectory: true)),
                    .childrenOf(appSupport.appendingPathComponent("Adobe/Common/PTX", isDirectory: true)),
                    .finalCutRenders(home.appendingPathComponent("Movies", isDirectory: true)),
                    .foldersNamed(home.appendingPathComponent("Pictures", isDirectory: true), names: ["* Previews.lrdata"], maxDepth: 4),
                    // DaVinci Resolve
                    .childrenOf(home.appendingPathComponent("Movies/CacheClip", isDirectory: true)),
                    .childrenOf(appSupport.appendingPathComponent("Blackmagic Design/DaVinci Resolve/CacheClip", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent("Movies/.gallery", isDirectory: true)),
                    // CapCut
                    .foldersNamed(home.appendingPathComponent("Movies/CapCut", isDirectory: true), names: ["Cache", "GPUCache", "Code Cache", "Draft Cache", "videoCache", "Effect Cache"], maxDepth: 4),
                    .foldersNamed(containers.appendingPathComponent("com.lemon.lvoverseas/Data/Movies", isDirectory: true), names: ["Cache", "GPUCache", "Code Cache", "videoCache"], maxDepth: 5),
                    .foldersNamed(appSupport.appendingPathComponent("CapCut", isDirectory: true), names: ["Cache", "GPUCache", "Code Cache", "videoCache"], maxDepth: 4),
                    // iMovie / Final Cut / Motion / Compressor
                    .childrenOf(containers.appendingPathComponent("com.apple.iMovieApp/Data/Library/Caches", isDirectory: true)),
                    .childrenOf(library.appendingPathComponent("Caches/com.apple.FinalCut", isDirectory: true)),
                    // Premiere / After Effects / Audition
                    .childrenOf(library.appendingPathComponent("Caches/Adobe", isDirectory: true)),
                ],
                group: .review,
                personal: true,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                ownerBundleIDs: ["com.adobe.premierepro", "com.adobe.aftereffects", "com.adobe.ame", "com.apple.finalcut", "com.adobe.lightroomclassiccc7", "com.adobe.photoshop", "com.blackmagic-design.davinciresolve", "com.lemon.lvoverseas", "com.apple.imovieapp"]
            ),
            CategoryDefinition(
                id: "aimodels",
                title: "IA: modelos e caches baixados",
                detail: "Modelos de IA locais (Ollama, LM Studio, Hugging Face, PyTorch, Whisper) e caches de assistentes. Costumam ocupar dezenas de GB e baixam de novo quando necessário. Revise a lista e marque só o que não usa mais.",
                symbol: "brain",
                sources: [
                    .childrenOf(home.appendingPathComponent(".ollama/models/blobs", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/huggingface/hub", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/torch", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/whisper", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/lm-studio", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".lmstudio/models", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/gpt4all", isDirectory: true)),
                    .childrenOf(appSupport.appendingPathComponent("nomic.ai/GPT4All", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent("Library/Application Support/Jan/data/models", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/whisper.cpp", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent("Library/Application Support/MacWhisper/models", isDirectory: true)),
                    .childrenOf(home.appendingPathComponent(".cache/comfyui", isDirectory: true)),
                    .foldersNamed(appSupport.appendingPathComponent("Cursor", isDirectory: true), names: ["CachedData", "CachedExtensionVSIXs", "Cache", "Code Cache", "GPUCache"], maxDepth: 3),
                    .foldersNamed(appSupport.appendingPathComponent("Claude", isDirectory: true), names: ["Cache", "Code Cache", "GPUCache", "vm_bundles"], maxDepth: 3),
                    .foldersNamed(appSupport.appendingPathComponent("Windsurf", isDirectory: true), names: ["CachedData", "Cache", "Code Cache", "GPUCache"], maxDepth: 3),
                ],
                group: .review,
                selectedByDefault: false,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                ownerBundleIDs: ["com.exafunction.windsurf", "com.todesktop.230313mzl4w4u92", "com.anthropic.claudefordesktop", "com.electron.ollama"]
            ),
            CategoryDefinition(
                id: "messageattachments",
                title: "Anexos antigos do Mensagens e Mail",
                detail: "Vídeos, PDFs e arquivos pesados recebidos no iMessage ou Apple Mail há mais de 90 dias. Vão para a Lixeira para você revisar.",
                symbol: "paperclip",
                sources: [
                    .oldFilesIn(library.appendingPathComponent("Messages/Attachments", isDirectory: true), days: 90),
                    .oldFilesIn(containers.appendingPathComponent("com.apple.mail/Data/Library/Mail Downloads", isDirectory: true), days: 90),
                ],
                removal: .moveToTrash,
                group: .review,
                personal: true,
                selectedByDefault: false,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                minAgeDays: 90
            ),
            CategoryDefinition(
                id: "installers",
                title: "Instaladores antigos",
                detail: "Arquivos .dmg, .pkg e .iso em Downloads, na Mesa e atualizações antigas de iPhone/iPad. Depois de instalado, não servem mais.",
                symbol: "shippingbox",
                sources: [
                    .childrenOf(downloads),
                    .childrenOf(home.appendingPathComponent("Desktop", isDirectory: true)),
                    .childrenOf(library.appendingPathComponent("iTunes/iPhone Software Updates", isDirectory: true)),
                    .childrenOf(library.appendingPathComponent("iTunes/iPad Software Updates", isDirectory: true)),
                ],
                removal: .moveToTrash,
                group: .review,
                allowSensitiveRoots: true,
                allowedExtensions: ["dmg", "pkg", "mpkg", "iso", "ipsw", "xip"],
                filesOnly: true
            ),
            CategoryDefinition(
                id: "olddownloads",
                title: "Downloads esquecidos",
                detail: "Arquivos soltos na pasta Downloads que ninguém mexe há mais de 90 dias. Confira a lista: o que você marcar vai para a Lixeira (dá para recuperar). Pastas nunca entram aqui.",
                symbol: "tray.and.arrow.down.fill",
                sources: [.childrenOf(downloads)],
                removal: .moveToTrash,
                group: .review,
                selectedByDefault: false,
                hideWhenEmpty: true,
                minAgeDays: 90,
                blockedExtensions: ["dmg", "pkg", "mpkg", "iso", "ipsw", "xip", "crdownload", "part", "download", "opdownload", "partial"],
                filesOnly: true
            ),
            CategoryDefinition(
                id: "emptyfolders",
                title: "Pastas vazias esquecidas",
                detail: "Pastas completamente vazias em Downloads e na Mesa. Vão para a Lixeira.",
                symbol: "folder.badge.questionmark",
                sources: [
                    .emptyFoldersIn(downloads),
                    .emptyFoldersIn(home.appendingPathComponent("Desktop", isDirectory: true)),
                ],
                removal: .moveToTrash,
                group: .review,
                selectedByDefault: false,
                hideWhenEmpty: true,
                allowSensitiveRoots: true
            ),
            CategoryDefinition(
                id: "macinstallers",
                title: "Instaladores do macOS",
                detail: "Apps “Instalar macOS…” que ficam na pasta Aplicativos depois de uma atualização. Ocupam de 12 a 15 GB cada.",
                symbol: "arrow.down.app",
                sources: [.childrenOf(URL(fileURLWithPath: "/Applications", isDirectory: true))],
                removal: .moveToTrash,
                group: .review,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                includedPrefixes: ["install macos", "instalar macos", "install os x"],
                allowedExtensions: ["app"]
            ),
            CategoryDefinition(
                id: "unusedapps",
                title: "Apps sem uso há mais de 4 meses",
                detail: "Programas que você não abre há muito tempo. Vão para a Lixeira, então dá para recuperar. Revise com calma.",
                symbol: "app.dashed",
                sources: [
                    .unusedApps(URL(fileURLWithPath: "/Applications", isDirectory: true), days: 120),
                    .unusedApps(home.appendingPathComponent("Applications", isDirectory: true), days: 120),
                ],
                removal: .moveToTrash,
                group: .review,
                selectedByDefault: false,
                allowSensitiveRoots: true
            ),
            CategoryDefinition(
                id: "orphans",
                title: "Restos de apps que você já apagou",
                detail: "Pastas de configuração e cache de programas que não estão mais no Mac. Vão para a Lixeira, então dá para recuperar.",
                symbol: "puzzlepiece.extension",
                sources: [
                    .orphans(appSupport),
                    .orphans(library.appendingPathComponent("Caches", isDirectory: true)),
                    .orphans(library.appendingPathComponent("Logs", isDirectory: true)),
                    .orphans(library.appendingPathComponent("Saved Application State", isDirectory: true)),
                    .orphans(library.appendingPathComponent("HTTPStorages", isDirectory: true)),
                    .orphans(library.appendingPathComponent("WebKit", isDirectory: true)),
                ],
                removal: .moveToTrash,
                group: .review,
                selectedByDefault: false,
                hideWhenEmpty: true,
                allowSensitiveRoots: true,
                minAgeDays: 30
            ),
            CategoryDefinition(
                id: "iosbackups",
                title: "Backups antigos de iPhone/iPad",
                detail: "Cópias de segurança de aparelhos feitas pelo Finder. Se você usa backup no iCloud, normalmente não precisa delas.",
                symbol: "iphone",
                sources: [.childrenOf(appSupport.appendingPathComponent("MobileSync/Backup", isDirectory: true))],
                removal: .moveToTrash,
                group: .review,
                selectedByDefault: false,
                hideWhenEmpty: true,
                allowSensitiveRoots: true
            ),
        ]
    }
}
