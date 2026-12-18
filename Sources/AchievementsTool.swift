import SwiftUI
import AppKit
import AVFoundation

// MARK: - Conquistas

enum Achievement: String, CaseIterable, Identifiable, Codable {
    case firstMission, firstGB, tenGB, hundredGB, tenCleans, bigBang, organizer, uninstaller, cloneHunter, trashMaster, nightOwl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .firstMission: return "Primeira missão"
        case .firstGB: return "1 GB detonado"
        case .tenGB: return "10 GB detonados"
        case .hundredGB: return "100 GB: Lenda"
        case .tenCleans: return "Faxineiro de elite"
        case .bigBang: return "Big Bang"
        case .organizer: return "Mesa limpa"
        case .uninstaller: return "Exterminador"
        case .cloneHunter: return "Caçador de clones"
        case .trashMaster: return "Lixeira zerada"
        case .nightOwl: return "Coruja da madrugada"
        }
    }

    var hint: String {
        switch self {
        case .firstMission: return "Faça a primeira limpeza."
        case .firstGB: return "Libere 1 GB no total."
        case .tenGB: return "Libere 10 GB no total."
        case .hundredGB: return "Libere 100 GB no total."
        case .tenCleans: return "Faça 10 limpezas."
        case .bigBang: return "Libere 5 GB de uma vez só."
        case .organizer: return "Organize uma pasta."
        case .uninstaller: return "Desinstale um app pelo TurboClean."
        case .cloneHunter: return "Apague duplicados ou fotos parecidas."
        case .trashMaster: return "Esvazie a Lixeira pelo TurboClean."
        case .nightOwl: return "Faça uma limpeza entre meia-noite e 5h."
        }
    }

    var symbol: String {
        switch self {
        case .firstMission: return "flag.checkered"
        case .firstGB: return "bolt.fill"
        case .tenGB: return "bolt.circle.fill"
        case .hundredGB: return "crown.fill"
        case .tenCleans: return "star.circle.fill"
        case .bigBang: return "burst.fill"
        case .organizer: return "square.grid.3x3.fill"
        case .uninstaller: return "xmark.app.fill"
        case .cloneHunter: return "doc.on.doc.fill"
        case .trashMaster: return "trash.slash.fill"
        case .nightOwl: return "moon.stars.fill"
        }
    }

    /// Skin que esta conquista libera.
    var unlocksTheme: ThemeKind? { ThemeKind.allCases.first { $0.unlockedBy == self } }
}

struct LevelInfo {
    let level: Int
    let rank: String
    let progress: Double
    let xpInLevel: Int
    let xpForLevel: Int
}

@MainActor
final class AchievementStore: ObservableObject {
    @Published private(set) var xp = 0
    @Published private(set) var unlocked: Set<Achievement> = []
    @Published var toast: Achievement?
    @Published var levelUp: Int?

    private var announced: Set<String>
    private var lastLevel: Int
    private weak var history: HistoryStore?
    /// XP extra de missões, ofensiva, baús e recordes (3.0).
    private var bonusXP: Int { UserDefaults.standard.integer(forKey: "bonusXP") }

    func addBonus(_ amount: Int) {
        UserDefaults.standard.set(bonusXP + amount, forKey: "bonusXP")
        recompute(history?.entries ?? [], silent: false)
    }

    init() {
        let d = UserDefaults.standard
        announced = Set(d.stringArray(forKey: "achievementsAnnounced") ?? [])
        lastLevel = d.integer(forKey: "lastLevel")
    }

    /// Liga às ações do histórico: XP e conquistas saem dele.
    func attach(_ history: HistoryStore) {
        self.history = history
        GameStore.shared.achievements = self
        let first = UserDefaults.standard.object(forKey: "achievementsAnnounced") == nil
        recompute(history.entries, silent: first)
        history.onAdd = { [weak self, weak history] entry in
            guard let self = self, let history = history else { return }
            let game = GameStore.shared
            switch entry.kind {
            case .clean:
                if entry.title == "Esvaziou a Lixeira" { game.event(.trash) }
                game.event(.freed(entry.bytes))
            case .organize: game.event(.organize)
            case .duplicates:
                if entry.title.hasPrefix("Desinstalou") { game.event(.uninstall) } else { game.event(.dupes) }
                game.event(.freed(entry.bytes))
            }
            self.recompute(history.entries, silent: false)
        }
    }

    func isUnlocked(_ kind: ThemeKind) -> Bool {
        if let a = kind.unlockedBy {
            return unlocked.contains(a)
        }
        return Unlocks.theme(kind)
    }

    var info: LevelInfo { Self.levelInfo(xp) }

    nonisolated static func levelInfo(_ xp: Int) -> LevelInfo {
        var level = 1
        var rest = xp
        var need = 250
        while rest >= need {
            rest -= need
            level += 1
            need = 250 + (level - 1) * 150
        }
        let ranks = ["Recruta", "Cadete", "Piloto", "Hacker", "Capitão", "Comandante", "Lenda Turbo"]
        return LevelInfo(level: level, rank: ranks[min(level - 1, ranks.count - 1)], progress: Double(rest) / Double(need), xpInLevel: rest, xpForLevel: need)
    }

    static func xp(for e: HistoryEntry) -> Int {
        if e.undone { return 0 }
        if e.kind == .organize { return 25 + min(300, e.moves.count) }
        return 25 + min(500, Int(e.bytes / 50_000_000) * 5)
    }

    private func recompute(_ entries: [HistoryEntry], silent: Bool) {
        var total = entries.reduce(0) { $0 + Self.xp(for: $1) }
        let freedEntries = entries.filter { $0.kind != .organize }
        let freed = freedEntries.reduce(Int64(0)) { $0 + $1.bytes }
        let cleans = entries.filter { $0.kind == .clean }
        let gb: Int64 = 1_073_741_824
        var got: Set<Achievement> = []
        if !cleans.isEmpty { got.insert(.firstMission) }
        if freed >= gb { got.insert(.firstGB) }
        if freed >= 10 * gb { got.insert(.tenGB) }
        if freed >= 100 * gb { got.insert(.hundredGB) }
        if cleans.count >= 10 { got.insert(.tenCleans) }
        if freedEntries.contains(where: { $0.bytes >= 5 * gb }) { got.insert(.bigBang) }
        if entries.contains(where: { $0.kind == .organize }) { got.insert(.organizer) }
        if entries.contains(where: { $0.title.hasPrefix("Desinstalou") }) { got.insert(.uninstaller) }
        if entries.contains(where: { $0.kind == .duplicates && ($0.title.contains("Duplicados") || $0.title.lowercased().contains("parecid") || $0.title.contains("Prints")) }) { got.insert(.cloneHunter) }
        if entries.contains(where: { $0.title == "Esvaziou a Lixeira" }) { got.insert(.trashMaster) }
        if cleans.contains(where: { Calendar.current.component(.hour, from: $0.date) < 5 }) { got.insert(.nightOwl) }
        total += got.count * 100 + bonusXP
        xp = total
        UserDefaults.standard.set(total, forKey: "lastXP")
        unlocked = got

        let fresh = got.filter { !announced.contains($0.rawValue) }
        announced.formUnion(got.map { $0.rawValue })
        UserDefaults.standard.set(Array(announced), forKey: "achievementsAnnounced")
        let level = Self.levelInfo(total).level
        if !silent {
            if let a = fresh.first {
                toast = a
                GameStore.shared.addCoins(60)
                SoundFX.shared.play(.success)
                MascotVoice.shared.say("Conquista liberada: \(a.title)!")
            } else if lastLevel > 0, level > lastLevel {
                levelUp = level
                GameStore.shared.addCoins(100)
                GameStore.shared.grantChest(reason: "Subiu para o nível \(level)")
                SoundFX.shared.play(.turbo)
                MascotVoice.shared.say("Subiu para o nível \(level)!")
            }
        }
        lastLevel = level
        UserDefaults.standard.set(level, forKey: "lastLevel")
    }
}

// MARK: - Barra de XP

struct XPBar: View {
    let theme: Theme
    @EnvironmentObject var achievements: AchievementStore
    var compact = false

    var body: some View {
        let info = achievements.info
        HStack(spacing: 8) {
            ZStack {
                Circle().fill(theme.secondary.opacity(0.25))
                Circle().stroke(theme.secondary, lineWidth: 2)
                Text("\(info.level)").font(.mono(compact ? 12 : 14, .black)).foregroundColor(theme.text)
            }
            .frame(width: compact ? 30 : 36, height: compact ? 30 : 36)
            .neonGlow(theme.secondary, radius: 5)
            if !compact {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(info.rank.uppercased()).font(.mono(10, .bold)).foregroundColor(theme.secondary)
                        Spacer()
                        Text("\(info.xpInLevel)/\(info.xpForLevel) XP").font(.mono(9)).foregroundColor(theme.dim)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.dim.opacity(0.25))
                            Capsule()
                                .fill(LinearGradient(colors: [theme.secondary, theme.primary], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, geo.size.width * info.progress))
                                .neonGlow(theme.primary, radius: 4)
                        }
                    }
                    .frame(height: 7)
                }
            }
        }
        .help("Nível \(info.level) · \(info.rank) · \(achievements.xp) XP")
        .animation(.spring(), value: achievements.xp)
    }
}

/// Aviso de conquista/nível que desce no topo da janela.
struct AchievementToastView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var achievements: AchievementStore

    var body: some View {
        let theme = app.theme
        VStack {
            if let a = achievements.toast {
                banner(theme, symbol: a.symbol, title: "CONQUISTA LIBERADA", subtitle: a.title + (a.unlocksTheme.map { " · skin \($0.label) liberada" } ?? ""))
                    .onAppear { dismissLater { achievements.toast = nil } }
            } else if let level = achievements.levelUp {
                banner(theme, symbol: "arrow.up.circle.fill", title: "LEVEL UP!", subtitle: "Nível \(level) · \(AchievementStore.levelInfo(achievements.xp).rank)")
                    .onAppear { dismissLater { achievements.levelUp = nil } }
            }
            Spacer()
        }
        .padding(.top, 18)
        .allowsHitTesting(false)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: achievements.toast)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: achievements.levelUp)
    }

    private func dismissLater(_ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { withAnimation { action() } }
    }

    private func banner(_ theme: Theme, symbol: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .bold))
                .foregroundColor(theme.secondary)
                .neonGlow(theme.secondary, radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                GlitchText(text: title, font: .mono(14, .black), color: theme.primary, theme: theme)
                Text(subtitle).font(.mono(12, .bold)).foregroundColor(theme.text)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .neonPanel(theme, glow: true)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

// MARK: - Robô mascote

enum MascotMood {
    case happy, sad, eating, idle, worried
}

enum MascotTips {
    static let all = [
        "Caches voltam com o tempo. Uma limpeza por semana mantém o Mac leve.",
        "Esvazie a Lixeira: o que está lá ainda ocupa espaço!",
        "O Mapa do disco mostra quem está comendo seu SSD.",
        "Apps que abrem sozinhos deixam o Mac lento para ligar. Veja em Inicialização.",
        "No Organizador você pode vigiar uma pasta e eu arrumo sozinho.",
        "Fotos parecidas e prints antigos ocupam muito. Dá uma olhada lá!",
        "Desinstalar pelo TurboClean leva junto os restos do app.",
        "Quando o disco ficar abaixo de 5 GB livres, eu limpo sozinho.",
        "Dá para limpar pelo raio lá na barra de cima, sem abrir o app.",
        "Ganhe conquistas para liberar as skins Matrix, Tron e TV de Tubo.",
    ]
    static func random() -> String { all.randomElement() ?? all[0] }
}

/// Robozinho em pixel art desenhado no Canvas.
struct RobotSprite: View {
    let theme: Theme
    let mood: MascotMood
    var size: CGFloat = 90
    var outfitOverride: RobotOutfit? = nil
    @AppStorage("robotOutfit") private var outfitRaw = RobotOutfit.none.rawValue

    var body: some View {
        let outfit = outfitOverride ?? RobotOutfit(rawValue: outfitRaw) ?? .none
        let evoLevel = Unlocks.level()
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, sz in
                let px = sz.width / 16
                let bounce: CGFloat
                switch mood {
                case .happy: bounce = CGFloat(abs(sin(t * 6))) * -px * 1.2
                case .eating: bounce = CGFloat(sin(t * 14)) * px * 0.3
                case .sad: bounce = px * 0.6
                default: bounce = CGFloat(sin(t * 2)) * px * 0.4
                }
                func cell(_ x: Int, _ y: Int, _ c: Color, w: Int = 1, h: Int = 1) {
                    ctx.fill(Path(CGRect(x: CGFloat(x) * px, y: CGFloat(y) * px + bounce, width: CGFloat(w) * px, height: CGFloat(h) * px)), with: .color(c))
                }
                let body = RobotColor.current.color ?? theme.primary
                let dark = theme.background
                let accent = theme.secondary
                // Evolução visual por patente: aura a partir do Nv. 3 e faíscas orbitando a partir do Nv. 5
                if evoLevel >= 3 {
                    let pulse = 0.16 + 0.1 * sin(t * 3.2)
                    let auraRect = CGRect(x: px * 1.2, y: px * 1.2 + bounce, width: sz.width - px * 2.4, height: sz.height - px * 2.4)
                    ctx.stroke(Path(ellipseIn: auraRect), with: .color(accent.opacity(pulse)), lineWidth: evoLevel >= 5 ? 2.5 : 1.5)
                }
                if evoLevel >= 5 {
                    for i in 0..<3 {
                        let angle = t * 2.2 + Double(i) * (Double.pi * 2 / 3)
                        let sx = sz.width / 2 + CGFloat(cos(angle)) * (sz.width * 0.44)
                        let sy = sz.height / 2 + CGFloat(sin(angle)) * (sz.height * 0.4) + bounce
                        ctx.fill(Path(CGRect(x: sx - px * 0.35, y: sy - px * 0.35, width: px * 0.7, height: px * 0.7)), with: .color(Color.yellow.opacity(0.85)))
                    }
                }
                // Antena (evolui para dupla dourada no nível 5+)
                let blink = Int(t * 3) % 2 == 0
                if evoLevel >= 5 {
                    cell(6, 0, blink ? Color.yellow : accent, w: 1)
                    cell(9, 0, blink ? Color.yellow : accent, w: 1)
                    cell(7, 1, Color.yellow.opacity(0.85), w: 2)
                } else {
                    cell(7, 0, blink ? accent : accent.opacity(0.4), w: 2)
                    cell(7, 1, body.opacity(0.7), w: 2)
                }
                // Cabeça
                cell(3, 2, body, w: 10, h: 6)
                cell(2, 3, body, w: 1, h: 4)
                cell(13, 3, body, w: 1, h: 4)
                // Tela do rosto
                cell(4, 3, dark, w: 8, h: 4)
                // Olhos
                let eyesClosed = (t.truncatingRemainder(dividingBy: 4)) < 0.15
                switch mood {
                case .sad, .worried:
                    cell(5, 5, accent, w: 2); cell(9, 5, accent, w: 2)
                    cell(5, 4, accent); cell(10, 4, accent)
                case .happy:
                    cell(5, 4, accent); cell(6, 3, accent); cell(7, 4, accent)
                    cell(8, 4, accent); cell(9, 3, accent); cell(10, 4, accent)
                default:
                    if eyesClosed {
                        cell(5, 5, accent, w: 2); cell(9, 5, accent, w: 2)
                    } else {
                        cell(5, 4, accent, w: 2, h: 2); cell(9, 4, accent, w: 2, h: 2)
                    }
                }
                // Boca
                switch mood {
                case .eating:
                    let open = Int(t * 8) % 2 == 0
                    cell(6, 6, open ? accent : dark, w: 4, h: 1)
                case .sad:
                    cell(6, 6, body.opacity(0.5), w: 4)
                default:
                    break
                }
                // Roupa / acessório
                outfit.draw({ x, y, c, w, h in cell(x, y + 1, c, w: w, h: h) }, theme: theme)
                // Corpo
                cell(4, 8, body.opacity(0.85), w: 8, h: 5)
                cell(6, 9, accent, w: 4, h: 2)
                cell(7, 9, dark, w: 2, h: 1)
                // Braços
                let wave = mood == .happy ? Int(t * 6) % 2 : 0
                cell(2, 8 - wave, body.opacity(0.8), w: 2, h: 3)
                cell(12, 8 - wave, body.opacity(0.8), w: 2, h: 3)
                // Pernas / esteiras
                cell(4, 13, body.opacity(0.7), w: 3, h: 2)
                cell(9, 13, body.opacity(0.7), w: 3, h: 2)
                // Migalhas de lixo quando come
                if mood == .eating {
                    for i in 0..<4 {
                        let phase = (t * 2 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1)
                        let x = 15 - phase * 9
                        ctx.fill(Path(CGRect(x: CGFloat(x) * px, y: (6 + CGFloat(i % 2)) * px + bounce, width: px * 0.8, height: px * 0.8)), with: .color(theme.danger.opacity(1 - phase)))
                    }
                }
            }
            .frame(width: size, height: size)
            .neonGlow(theme.primary, radius: 6)
        }
    }
}

/// Robô + balão de fala com dica.
struct MascotView: View {
    let theme: Theme
    let mood: MascotMood
    let message: String
    var size: CGFloat = 80
    @State private var tip: String?
    @State private var voiceOn = MascotVoice.shared.enabled

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            RobotSprite(theme: theme, mood: mood, size: size)
                .onTapGesture {
                    SoundFX.shared.play(.bootLine)
                    let t = MascotTips.random()
                    tip = t
                    MascotVoice.shared.say(t)
                }
                .help("Clique no robô para ganhar uma dica")
            VStack(alignment: .leading, spacing: 6) {
                Text(tip ?? message)
                    .font(.mono(11, .bold))
                    .foregroundColor(theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 260, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10).fill(theme.panel)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.primary.opacity(0.6), lineWidth: 1))
                    )
                    .animation(.easeInOut, value: tip)
                Button {
                    voiceOn.toggle()
                    MascotVoice.shared.enabled = voiceOn
                    if voiceOn { MascotVoice.shared.say(tip ?? message) }
                } label: {
                    Image(systemName: voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 12))
                        .foregroundColor(voiceOn ? theme.primary : theme.dim)
                }
                .buttonStyle(.plain)
                .help(voiceOn ? "Robô falante ligado" : "Ligar a voz do robô")
            }
        }
        .onChange(of: message) { _ in tip = nil }
    }
}

// MARK: - Fliperama (conquistas, skins, placar, ficha de missão)

struct ArcadeView: View {
    enum ArcadeTab: String, CaseIterable, Identifiable {
        case play, minigame, shop, garage, trophies, card
        var id: String { rawValue }
        var title: String {
            switch self {
            case .play: return "Missões & Chefe"
            case .minigame: return "Caça ao Lixo"
            case .shop: return "Loja"
            case .garage: return "Robô & Skins"
            case .trophies: return "Conquistas"
            case .card: return "Ficha do Mês"
            }
        }
        var symbol: String {
            switch self {
            case .play: return "flame.fill"
            case .minigame: return "gamecontroller.fill"
            case .shop: return "bag.fill"
            case .garage: return "paintpalette.fill"
            case .trophies: return "trophy.fill"
            case .card: return "ticket.fill"
            }
        }
    }

    @EnvironmentObject var app: AppState
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var achievements: AchievementStore
    @ObservedObject private var game = GameStore.shared
    @ObservedObject private var ai = GeminiAI.shared
    @State private var tab: ArcadeTab = .play
    @State private var monthOffset = 0
    @State private var exportMessage: String?
    @AppStorage("robotOutfit") private var robotOutfit = RobotOutfit.none.rawValue
    @AppStorage("robotColor") private var robotColor = RobotColor.theme.rawValue
    @AppStorage("soundPack") private var soundPackRaw = SoundPack.classic8bit.rawValue

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // MARQUISE DE GABINETE DE FLIPERAMA
                arcadeMarquee(theme)

                // PLACAR DE MÁQUINA ARCADE (4 caixinhas iluminadas)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], spacing: 12) {
                    scoreCard(theme, "externaldrive.fill.badge.minus", formatBytes(history.totalFreed), "LIBERADOS", theme.primary)
                    scoreCard(theme, "sparkles", "\(history.entries.filter { $0.kind == .clean }.count)", "LIMPEZAS", theme.secondary)
                    scoreCard(theme, "trophy.fill", formatBytes(history.entries.filter { $0.kind != .organize }.map(\.bytes).max() ?? 0), "RECORDE", theme.accent)
                    scoreCard(theme, "gamecontroller.fill", "\(game.minigameBestScore) pts", "CAÇA AO LIXO", Color.yellow)
                }

                // BOTÕES DE FICHA / ABAS DO FLIPERAMA
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ArcadeTab.allCases) { item in
                            let tint: Color = item == .minigame ? theme.accent : (item == .shop ? Color.yellow : (item == .trophies ? theme.secondary : theme.primary))
                            Button {
                                SoundFX.shared.play(.click)
                                withAnimation(.easeOut(duration: 0.16)) { tab = item }
                            } label: {
                                Label(item.title, systemImage: item.symbol)
                            }
                            .buttonStyle(NeonButtonStyle(color: tint, prominent: tab == item))
                        }
                    }
                }

                switch tab {
                case .play:
                    GamePanels(theme: theme)

                    sectionTitle(theme, "lock.open.fill", "DESBLOQUEIOS DE PATENTE & LOJA")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], spacing: 12) {
                        ForEach([VoiceChoice.cadu, .faber, .jeff]) { v in
                            unlockTile(theme, "waveform", "Voz \(v.name)", Unlocks.voice(v), "Nível \(Unlocks.voiceLevel(v))")
                        }
                        ForEach(SoundPack.allCases.filter { $0.shopPrice != nil }) { p in
                            unlockTile(theme, p.symbol, "Som \(p.label)", Unlocks.soundPack(p), "\(p.shopPrice ?? 0) fichas")
                        }
                        ForEach(AIPersona.allCases.filter { $0.shopPrice != nil }) { p in
                            unlockTile(theme, p.symbol, "IA \(p.label)", Unlocks.persona(p), "\(p.shopPrice ?? 0) fichas")
                        }
                    }

                case .minigame:
                    ArcadeGameView(theme: theme)

                case .shop:
                    ArcadeShopView(theme: theme)

                case .trophies:
                    sectionTitle(theme, "trophy.fill", "CONQUISTAS (\(achievements.unlocked.count)/\(Achievement.allCases.count))")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
                        ForEach(Achievement.allCases) { a in
                            let on = achievements.unlocked.contains(a)
                            ZStack(alignment: .topTrailing) {
                                VStack(spacing: 8) {
                                    CRTIcon(theme: theme, symbol: on ? a.symbol : "lock.fill", color: on ? theme.secondary : theme.dim, size: 52, lit: on)
                                    Text(a.title)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundColor(on ? theme.text : theme.dim)
                                        .multilineTextAlignment(.center).lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, minHeight: 112)
                                .padding(12)
                                .vintagePanel(theme, color: on ? theme.secondary : theme.dim, lit: on)
                                .opacity(on ? 1 : 0.65)

                                HelpButton(theme: theme, text: a.hint + (a.unlocksTheme.map { " Libera a skin \($0.label)." } ?? ""), compact: true)
                                    .padding(8)
                            }
                        }
                    }

                case .garage:
                    sectionTitle(theme, "paintpalette.fill", "SKINS DO CONSOLE")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
                        ForEach(ThemeKind.allCases) { kind in
                            SkinTile(kind: kind, current: app.themeKind == kind, locked: !achievements.isUnlocked(kind)) {
                                SoundFX.shared.play(.whoosh)
                                withAnimation { app.themeKind = kind }
                            }
                        }
                    }

                    sectionTitle(theme, "speaker.wave.2.fill", "PACOTE DE SOM DO APP")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                        ForEach(SoundPack.allCases) { pack in
                            let locked = !Unlocks.soundPack(pack)
                            let selected = soundPackRaw == pack.rawValue
                            Button {
                                guard !locked else { return }
                                soundPackRaw = pack.rawValue
                                SoundFX.shared.pack = pack
                                SoundFX.shared.play(.success)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: locked ? "lock.fill" : pack.symbol)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(selected ? theme.primary : (locked ? theme.dim : theme.secondary))
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pack.label).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(selected ? theme.primary : theme.text)
                                        Text(locked ? "\(pack.shopPrice ?? 0) fichas na Loja" : pack.subtitle)
                                            .font(.system(size: 10, design: .rounded)).foregroundColor(theme.dim).lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                                .vintagePanel(theme, color: selected ? theme.primary : theme.dim, lit: selected)
                                .opacity(locked ? 0.6 : 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    sectionTitle(theme, "brain.head.profile", "PERSONALIDADE DO ROBÔ IA (GEMINI)")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                        ForEach(AIPersona.allCases) { p in
                            let locked = !Unlocks.persona(p)
                            let selected = ai.persona == p
                            Button {
                                guard !locked else { return }
                                ai.persona = p
                                SoundFX.shared.play(.toggle)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: locked ? "lock.fill" : p.symbol)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(selected ? theme.accent : (locked ? theme.dim : theme.secondary))
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.label).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(selected ? theme.accent : theme.text)
                                        Text(locked ? "\(p.shopPrice ?? 0) fichas na Loja" : p.subtitle)
                                            .font(.system(size: 10, design: .rounded)).foregroundColor(theme.dim).lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(12)
                                .vintagePanel(theme, color: selected ? theme.accent : theme.dim, lit: selected)
                                .opacity(locked ? 0.6 : 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    sectionTitle(theme, "tshirt.fill", "GUARDA-ROUPA DO ROBÔ")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                        ForEach(RobotOutfit.allCases) { outfit in
                            let locked = !Unlocks.outfit(outfit)
                            let selected = robotOutfit == outfit.rawValue
                            Button {
                                guard !locked else { return }
                                SoundFX.shared.play(.toggle)
                                robotOutfit = outfit.rawValue
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        RobotSprite(theme: theme, mood: .idle, size: 64, outfitOverride: outfit)
                                        if locked {
                                            Color.black.opacity(0.55)
                                            Image(systemName: "lock.fill").foregroundColor(theme.dim)
                                        }
                                    }
                                    .frame(width: 70, height: 70)
                                    Text(outfit.label)
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .foregroundColor(selected ? theme.primary : theme.text)
                                    if locked {
                                        Text("Nível \(outfit.level) ou Loja").font(.arcade(9, .bold)).foregroundColor(theme.dim)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(10)
                                .vintagePanel(theme, color: selected ? theme.primary : theme.dim, lit: selected)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    sectionTitle(theme, "drop.fill", "LATARIA DO ROBÔ")
                    HStack(spacing: 14) {
                        ForEach(RobotColor.allCases) { c in
                            let locked = !Unlocks.color(c)
                            Button {
                                guard !locked else { return }
                                SoundFX.shared.play(.toggle)
                                robotColor = c.rawValue
                            } label: {
                                VStack(spacing: 5) {
                                    Circle().fill(c.color ?? theme.primary).frame(width: 34, height: 34)
                                        .overlay(Circle().stroke(robotColor == c.rawValue ? Color.white : .clear, lineWidth: 2.5))
                                        .overlay(locked ? Image(systemName: "lock.fill").font(.system(size: 12)).foregroundColor(.black) : nil)
                                    Text(locked ? "Nv. \(c.level)" : c.label)
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundColor(theme.dim)
                                }
                                .opacity(locked ? 0.5 : 1)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .vintagePanel(theme, color: theme.accent)

                case .card:
                    HStack {
                        sectionTitle(theme, "ticket.fill", "FICHA DE MISSÃO")
                        Spacer()
                        Button { monthOffset += 1 } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(NeonButtonStyle(color: theme.primary))
                        Text(monthTitle(monthOffset)).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundColor(theme.text).frame(minWidth: 140)
                        Button { monthOffset = max(0, monthOffset - 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(NeonButtonStyle(color: theme.primary))
                            .disabled(monthOffset == 0)
                        Button { export(theme) } label: { Label("Salvar imagem", systemImage: "square.and.arrow.down") }
                            .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                    }
                    MissionReportCard(theme: theme, month: monthTitle(monthOffset), stats: MonthStats(entries: entries(monthOffset)), level: achievements.info)
                        .frame(maxWidth: 640)
                    if let exportMessage {
                        Text(exportMessage).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundColor(theme.dim)
                    }
                }
            }
            .padding(26)
        }
    }

    /// Marquise neon de gabinete de fliperama com luzes LED, patente e barra de XP.
    private func arcadeMarquee(_ theme: Theme) -> some View {
        VStack(spacing: 16) {
            // Fileira de LEDs decorativos no topo da máquina
            HStack(spacing: 10) {
                ForEach(0..<12, id: \.self) { i in
                    PanelLED(color: i % 3 == 0 ? theme.primary : (i % 3 == 1 ? theme.secondary : theme.accent), on: true)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "bitcoinsign.circle.fill").foregroundColor(.yellow)
                    Text("\(game.coins) FICHAS").font(.arcade(11, .heavy)).foregroundColor(.yellow)
                }
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Capsule().fill(Color.yellow.opacity(0.16)))
                .overlay(Capsule().stroke(Color.yellow.opacity(0.6), lineWidth: 1))
                if game.streakShields > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "shield.lefthalf.filled").foregroundColor(theme.primary)
                        Text("\(game.streakShields)").font(.arcade(11, .heavy)).foregroundColor(theme.primary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(theme.primary.opacity(0.15)))
                }
                Text("PLAYER 1 · MICAEL")
                    .font(.arcade(11, .heavy))
                    .foregroundColor(theme.background)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Capsule().fill(theme.secondary))
                HelpButton(theme: theme, text: "Limpezas, missões, o Chefão da Semana e o minigame Caça ao Lixo dão XP e Fichas para comprar skins, pacotes de som, personalidades da IA e escudos de ofensiva.", compact: true)
            }

            HStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(RadialGradient(colors: [theme.primary.opacity(0.28), theme.background], center: .center, startRadius: 4, endRadius: 56))
                    ScanlinesOverlay().clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).opacity(0.45)
                    RobotSprite(theme: theme, mood: .happy, size: 86)
                }
                .frame(width: 98, height: 98)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.primary.opacity(0.75), lineWidth: 2))

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text("FLIPERAMA")
                            .font(.system(size: 30, weight: .heavy, design: .rounded))
                            .foregroundColor(theme.primary)
                            .neonGlow(theme.primary, radius: 8)
                        Text("NV. \(achievements.info.level)")
                            .font(.arcade(16, .heavy))
                            .foregroundColor(theme.background)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 8).fill(theme.accent))
                    }
                    XPBar(theme: theme).frame(maxWidth: 460)
                }
                Spacer()
            }
        }
        .padding(20)
        .vintagePanel(theme, color: theme.primary, lit: true)
    }

    private func scoreCard(_ theme: Theme, _ symbol: String, _ value: String, _ label: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            CRTIcon(theme: theme, symbol: symbol, color: color, size: 44, lit: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundColor(theme.dim)
                Text(value).font(.arcade(18, .heavy)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.65)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .vintagePanel(theme, color: color)
    }

    private func unlockTile(_ theme: Theme, _ symbol: String, _ title: String, _ on: Bool, _ req: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: on ? symbol : "lock.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(on ? theme.secondary : theme.dim)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(on ? theme.text : theme.dim)
                Text(on ? "Liberado" : req).font(.arcade(10, .bold)).foregroundColor(on ? theme.primary : theme.dim)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .vintagePanel(theme, color: on ? theme.secondary : theme.dim, lit: on)
    }

    private func sectionTitle(_ theme: Theme, _ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).font(.mono(13, .black)).foregroundColor(theme.secondary)
    }

    private func monthStart(_ offset: Int) -> Date {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        return cal.date(byAdding: .month, value: -offset, to: start) ?? start
    }

    private func monthTitle(_ offset: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = "LLLL yyyy"
        return f.string(from: monthStart(offset))
    }

    private func entries(_ offset: Int) -> [HistoryEntry] {
        let start = monthStart(offset)
        let end = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? Date()
        return history.entries.filter { $0.date >= start && $0.date < end && !$0.undone }
    }

    private func export(_ theme: Theme) {
        let card = MissionReportCard(theme: theme, month: monthTitle(monthOffset), stats: MonthStats(entries: entries(monthOffset)), level: achievements.info)
            .frame(width: 640)
            .background(theme.background)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            exportMessage = "Não consegui gerar a imagem."
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Ficha de missão TurboClean - \(monthTitle(monthOffset)).png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try png.write(to: url)
                exportMessage = "Ficha salva em \(url.lastPathComponent)."
                SoundFX.shared.play(.success)
            } catch {
                exportMessage = "Não consegui salvar a imagem."
            }
        }
    }
}

struct SkinTile: View {
    @EnvironmentObject var app: AppState
    let kind: ThemeKind
    let current: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        let t = Theme.make(kind)
        let theme = app.theme
        Button(action: { if !locked { action() } }) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(t.background)
                    HStack(spacing: 6) {
                        Circle().fill(t.primary).frame(width: 18)
                        Circle().fill(t.secondary).frame(width: 18)
                        Circle().fill(t.accent).frame(width: 18)
                    }
                    .neonGlow(t.primary, radius: 5)
                    if locked {
                        Color.black.opacity(0.6)
                        Image(systemName: "lock.fill").font(.system(size: 22)).foregroundColor(theme.dim)
                    }
                }
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                Text(kind.label).font(.mono(11, .bold)).foregroundColor(current ? theme.primary : theme.text)
                if locked, !kind.lockHint.isEmpty {
                    Text(kind.lockHint).font(.mono(9)).foregroundColor(theme.dim).multilineTextAlignment(.center).lineLimit(2)
                }
            }
            .padding(10)
            .neonPanel(theme, glow: current)
        }
        .buttonStyle(.plain)
        .help(locked ? "Bloqueada: \(kind.lockHint)" : "Usar a skin \(kind.label)")
    }
}

struct MonthStats {
    let freed: Int64
    let cleans: Int
    let organized: Int
    let removedApps: Int
    let actions: Int
    let best: HistoryEntry?

    init(entries: [HistoryEntry]) {
        freed = entries.filter { $0.kind != .organize }.reduce(0) { $0 + $1.bytes }
        cleans = entries.filter { $0.kind == .clean }.count
        organized = entries.filter { $0.kind == .organize }.reduce(0) { $0 + $1.moves.count }
        removedApps = entries.filter { $0.title.hasPrefix("Desinstalou") }.count
        actions = entries.count
        best = entries.filter { $0.kind != .organize }.max { $0.bytes < $1.bytes }
    }

    var grade: String {
        let gb = Double(freed) / 1_073_741_824
        switch gb {
        case 20...: return "S"
        case 8..<20: return "A"
        case 3..<8: return "B"
        case 0.5..<3: return "C"
        default: return actions > 0 ? "D" : "-"
        }
    }
}

/// Ficha de missão do mês (vira imagem PNG).
struct MissionReportCard: View {
    let theme: Theme
    let month: String
    let stats: MonthStats
    let level: LevelInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FICHA DE MISSÃO").font(.mono(20, .black)).foregroundColor(theme.primary)
                    Text("TURBOCLEAN // \(month.uppercased())").font(.mono(11, .bold)).foregroundColor(theme.dim)
                }
                Spacer()
                VStack(spacing: 0) {
                    Text(stats.grade).font(.mono(44, .black)).foregroundColor(theme.secondary)
                    Text("NOTA").font(.mono(9, .bold)).foregroundColor(theme.dim)
                }
                .neonGlow(theme.secondary, radius: 8)
            }
            Rectangle().fill(theme.primary.opacity(0.5)).frame(height: 1)
            HStack(spacing: 12) {
                stat("externaldrive.fill.badge.minus", formatBytes(stats.freed), "liberados")
                stat("sparkles", "\(stats.cleans)", "limpezas")
                stat("folder.fill", "\(stats.organized)", "organizados")
                stat("xmark.app.fill", "\(stats.removedApps)", "apps removidos")
            }
            if let best = stats.best, best.bytes > 0 {
                Label("Maior golpe: \(best.title) · \(formatBytes(best.bytes))", systemImage: "trophy.fill")
                    .font(.mono(11, .bold)).foregroundColor(theme.text)
            }
            HStack {
                Label("Nível \(level.level) · \(level.rank)", systemImage: "gamecontroller.fill")
                    .font(.mono(11, .bold)).foregroundColor(theme.secondary)
                Spacer()
                Text(stats.actions == 0 ? "Nenhuma missão neste mês." : "\(stats.actions) missões cumpridas")
                    .font(.mono(10)).foregroundColor(theme.dim)
            }
        }
        .padding(22)
        .background(
            RoundedRectangle(cornerRadius: 14).fill(theme.panel)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.primary, lineWidth: 1.5))
        )
    }

    private func stat(_ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundColor(theme.primary)
            Text(value).font(.mono(15, .black)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.mono(9)).foregroundColor(theme.dim)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Partículas (efeito desintegrar)

/// Explosão de pixels que sobe e some. Mostre por ~1,2 s.
struct DisintegrateParticles: View {
    let color: Color
    var count = 36
    @State private var start = Date()
    private struct P { let dx: Double; let dy: Double; let s: Double; let delay: Double }
    @State private var ps: [P] = []

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            Canvas { ctx, size in
                for p in ps {
                    let life = max(0, min(1, (t - p.delay) / 1.1))
                    guard life > 0, life < 1 else { continue }
                    let x = size.width / 2 + p.dx * size.width * 0.6 * life
                    let y = size.height / 2 + p.dy * size.height * life - 40 * life * life
                    ctx.fill(Path(CGRect(x: x, y: y, width: p.s, height: p.s)), with: .color(color.opacity(1 - life)))
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            start = Date()
            ps = (0..<count).map { _ in P(dx: .random(in: -1...1), dy: .random(in: -1...0.6), s: .random(in: 2...6), delay: .random(in: 0...0.35)) }
        }
    }
}
