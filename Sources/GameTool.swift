import SwiftUI
import AppKit

// MARK: - TurboClean 3.0: missões diárias, ofensiva, baú, recordes, temporadas e desbloqueios

/// O que libera cada coisa: nível (patente) ou prêmio do baú.
enum Unlocks {
    static func level() -> Int { AchievementStore.levelInfo(UserDefaults.standard.integer(forKey: "lastXP")).level }

    static func won(_ key: String) -> Bool {
        Set(UserDefaults.standard.stringArray(forKey: "chestPrizes") ?? []).contains(key)
    }

    static func voiceLevel(_ v: VoiceChoice) -> Int {
        switch v {
        case .cadu: return 2
        case .faber: return 3
        case .jeff: return 4
        default: return 1
        }
    }

    static func voice(_ v: VoiceChoice) -> Bool { level() >= voiceLevel(v) || won("voice." + v.rawValue) }
    static func outfit(_ o: RobotOutfit) -> Bool { level() >= o.level || won("outfit." + o.rawValue) }
    static func color(_ c: RobotColor) -> Bool { level() >= c.level || won("color." + c.rawValue) }

    /// Ferramentas que a patente libera (as de limpeza e segurança nunca ficam presas).
    static let cockpitLevel = 2
    static let cityLevel = 3
    static let robot3DLevel = 1
    static var cockpit: Bool { level() >= cockpitLevel || won("tool.cockpit") }
    static var city: Bool { level() >= cityLevel || won("tool.city") }
}

/// Cor da lataria do robô (prêmio).
enum RobotColor: String, CaseIterable, Identifiable {
    case theme, gold, ruby, emerald, chrome
    var id: String { rawValue }
    var label: String {
        switch self {
        case .theme: return "Cor da skin"
        case .gold: return "Dourado"
        case .ruby: return "Rubi"
        case .emerald: return "Esmeralda"
        case .chrome: return "Cromado"
        }
    }
    var level: Int {
        switch self {
        case .theme: return 1
        case .emerald: return 3
        case .ruby: return 5
        case .chrome: return 6
        case .gold: return 7
        }
    }
    var color: Color? {
        switch self {
        case .theme: return nil
        case .gold: return Color(red: 1, green: 0.8, blue: 0.2)
        case .ruby: return Color(red: 1, green: 0.2, blue: 0.35)
        case .emerald: return Color(red: 0.2, green: 1, blue: 0.55)
        case .chrome: return Color(white: 0.85)
        }
    }
    static var current: RobotColor { RobotColor(rawValue: UserDefaults.standard.string(forKey: "robotColor") ?? "") ?? .theme }
}

struct DailyMission: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let xp: Int
}

struct HighScore: Codable, Identifiable, Hashable {
    var id = UUID()
    let initials: String
    let bytes: Int64
    let date: Date
}

struct ChestPrize: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
}

enum GameEvent {
    case scan, freed(Int64), organize, trash, uninstall, dupes, visit(AppSection), turbo
}

@MainActor
final class GameStore: ObservableObject {
    static let shared = GameStore()

    @Published private(set) var missions: [DailyMission] = []
    @Published private(set) var doneToday: Set<String> = []
    @Published private(set) var streak = 0
    @Published private(set) var chests = 0
    @Published var openingChest: ChestPrize?
    @Published var record: HighScore?
    @Published private(set) var highScores: [HighScore] = []
    @Published private(set) var rareTrophies: [String] = []
    @Published var initials: String {
        didSet { UserDefaults.standard.set(String(initials.uppercased().prefix(3)), forKey: "playerInitials") }
    }

    weak var achievements: AchievementStore?

    private let d = UserDefaults.standard

    static let pool: [DailyMission] = [
        DailyMission(id: "scan", title: "Faça uma análise TURBO", symbol: "bolt.fill", xp: 60),
        DailyMission(id: "free500", title: "Libere 500 MB", symbol: "arrow.down.circle.fill", xp: 80),
        DailyMission(id: "organize", title: "Organize uma pasta", symbol: "folder.badge.gearshape", xp: 70),
        DailyMission(id: "trash", title: "Esvazie a Lixeira", symbol: "trash.fill", xp: 50),
        DailyMission(id: "monitor", title: "Confira o Monitor ao vivo", symbol: "waveform.path.ecg", xp: 40),
        DailyMission(id: "search", title: "Ache um arquivo pela Busca", symbol: "text.magnifyingglass", xp: 50),
        DailyMission(id: "crossdupes", title: "Procure cópias entre os HDs", symbol: "externaldrive.badge.checkmark", xp: 60),
        DailyMission(id: "workshop", title: "Passe na Oficina", symbol: "wrench.and.screwdriver.fill", xp: 40),
        DailyMission(id: "diskmap", title: "Veja o mapa do disco", symbol: "building.2.fill", xp: 40),
        DailyMission(id: "turbo", title: "Use o Turbo de um botão", symbol: "speedometer", xp: 60),
    ]

    private init() {
        initials = UserDefaults.standard.string(forKey: "playerInitials") ?? "MIC"
        streak = d.integer(forKey: "streakCount")
        chests = d.integer(forKey: "chestsPending")
        rareTrophies = d.stringArray(forKey: "rareTrophies") ?? []
        if let data = d.data(forKey: "highScores"), let list = try? JSONDecoder().decode([HighScore].self, from: data) {
            highScores = list
        }
        refreshDay()
    }

    static var todayKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// Escolhe 3 missões do dia (iguais o dia todo).
    func refreshDay() {
        let key = Self.todayKey
        var seed = key.unicodeScalars.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1.value) }
        var pool = Self.pool
        var picked: [DailyMission] = []
        while picked.count < 3 && !pool.isEmpty {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            picked.append(pool.remove(at: Int(seed >> 33) % pool.count))
        }
        missions = picked
        doneToday = Set(d.stringArray(forKey: "missionsDone-" + key) ?? [])
    }

    var allDoneToday: Bool { missions.allSatisfy { doneToday.contains($0.id) } }

    func event(_ e: GameEvent) {
        if missions.isEmpty || d.string(forKey: "missionsDay") != Self.todayKey {
            d.set(Self.todayKey, forKey: "missionsDay")
            refreshDay()
        }
        var ids: [String] = []
        var counts = true
        switch e {
        case .scan: ids = ["scan"]
        case .freed(let bytes):
            if bytes >= 500_000_000 { ids = ["free500"] }
            registerScore(bytes)
        case .organize: ids = ["organize"]
        case .trash: ids = ["trash"]
        case .uninstall: ids = []
        case .dupes: ids = ["crossdupes"]
        case .turbo: ids = ["turbo"]
        case .visit(let section):
            counts = false
            switch section {
            case .monitor: ids = ["monitor"]
            case .workshop: ids = ["workshop"]
            case .diskmap: ids = ["diskmap"]
            default: ids = []
            }
        }
        if counts { touchStreak() }
        for id in ids { complete(id) }
        checkRareTrophies()
    }

    func searched() { complete("search") }

    private func complete(_ id: String) {
        guard let m = missions.first(where: { $0.id == id }), !doneToday.contains(id) else { return }
        doneToday.insert(id)
        d.set(Array(doneToday), forKey: "missionsDone-" + Self.todayKey)
        achievements?.addBonus(m.xp)
        HUDCenter.shared.show("MISSÃO CUMPRIDA", "\(m.title) · +\(m.xp) XP", symbol: m.symbol)
        SoundFX.shared.play(.success)
        if allDoneToday {
            achievements?.addBonus(150)
            grantChest(reason: "Todas as missões do dia")
        }
    }

    // MARK: Ofensiva (dias seguidos)

    private func touchStreak() {
        let today = Self.todayKey
        let last = d.string(forKey: "streakLastDay")
        guard last != today else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let yesterday = f.string(from: Date().addingTimeInterval(-86_400))
        streak = last == yesterday ? streak + 1 : 1
        d.set(streak, forKey: "streakCount")
        d.set(today, forKey: "streakLastDay")
        d.set(max(streak, d.integer(forKey: "streakBest")), forKey: "streakBest")
        if [3, 7, 14, 30, 60, 100].contains(streak) {
            achievements?.addBonus(streak * 20)
            grantChest(reason: "Ofensiva de \(streak) dias")
            MascotVoice.shared.say("Ofensiva de \(streak) dias! Toma um baú de prêmio!")
        } else if streak > 1 {
            HUDCenter.shared.show("OFENSIVA", "\(streak) dias seguidos cuidando do Mac", symbol: "flame.fill")
        }
    }

    var bestStreak: Int { d.integer(forKey: "streakBest") }

    // MARK: Baú de prêmios

    func grantChest(reason: String) {
        chests += 1
        d.set(chests, forKey: "chestsPending")
        HUDCenter.shared.show("BAÚ GANHO", reason + " · abra no Fliperama", symbol: "shippingbox.fill")
    }

    static func allPrizes() -> [ChestPrize] {
        var list: [ChestPrize] = []
        for v in [VoiceChoice.cadu, .faber, .jeff] {
            list.append(ChestPrize(id: "voice." + v.rawValue, title: "Voz \(v.name)", symbol: "waveform"))
        }
        for o in RobotOutfit.allCases where o != .none {
            list.append(ChestPrize(id: "outfit." + o.rawValue, title: o.label + " do robô", symbol: o.symbol))
        }
        for c in RobotColor.allCases where c != .theme {
            list.append(ChestPrize(id: "color." + c.rawValue, title: "Lataria " + c.label, symbol: "paintpalette.fill"))
        }
        list.append(ChestPrize(id: "tool.cockpit", title: "Modo Cockpit", symbol: "airplane"))
        list.append(ChestPrize(id: "tool.city", title: "Cidade 3D do disco", symbol: "building.2.fill"))
        return list
    }

    func openChest() {
        guard chests > 0 else { return }
        chests -= 1
        d.set(chests, forKey: "chestsPending")
        var owned = Set(d.stringArray(forKey: "chestPrizes") ?? [])
        let candidates = Self.allPrizes().filter { !owned.contains($0.id) && !alreadyByLevel($0.id) }
        let prize: ChestPrize
        if let p = candidates.randomElement() {
            prize = p
            owned.insert(p.id)
            d.set(Array(owned), forKey: "chestPrizes")
        } else {
            prize = ChestPrize(id: "xp", title: "+300 XP", symbol: "star.fill")
            achievements?.addBonus(300)
        }
        SoundFX.shared.play(.turbo)
        withAnimation(.spring()) { openingChest = prize }
        MascotVoice.shared.say("Você ganhou: \(prize.title)!")
    }

    private func alreadyByLevel(_ id: String) -> Bool {
        let parts = id.split(separator: ".").map(String.init)
        guard parts.count == 2 else { return false }
        let lvl = Unlocks.level()
        switch parts[0] {
        case "voice": return VoiceChoice(rawValue: parts[1]).map { lvl >= Unlocks.voiceLevel($0) } ?? false
        case "outfit": return RobotOutfit(rawValue: parts[1]).map { lvl >= $0.level } ?? false
        case "color": return RobotColor(rawValue: parts[1]).map { lvl >= $0.level } ?? false
        case "tool": return parts[1] == "cockpit" ? lvl >= Unlocks.cockpitLevel : lvl >= Unlocks.cityLevel
        default: return false
        }
    }

    // MARK: Recordes (placar com iniciais)

    private func registerScore(_ bytes: Int64) {
        guard bytes > 50_000_000 else { return }
        let best = highScores.map(\.bytes).max() ?? 0
        let entry = HighScore(initials: String(initials.uppercased().prefix(3)), bytes: bytes, date: Date())
        highScores.append(entry)
        highScores.sort { $0.bytes > $1.bytes }
        highScores = Array(highScores.prefix(10))
        if let data = try? JSONEncoder().encode(highScores) { d.set(data, forKey: "highScores") }
        if bytes > best && best > 0 {
            withAnimation(.spring()) { record = entry }
            SoundFX.shared.play(.turbo)
            MascotVoice.shared.say("Novo recorde! \(formatBytes(bytes)) de uma vez só!")
            achievements?.addBonus(200)
        }
    }

    // MARK: Temporadas e troféus raros

    var seasonName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = "LLLL yyyy"
        return "Temporada " + f.string(from: Date()).capitalized
    }

    func seasonFreed(_ history: HistoryStore) -> Int64 {
        let cal = Calendar.current
        return history.entries.filter {
            $0.kind != .organize && !$0.undone && cal.isDate($0.date, equalTo: Date(), toGranularity: .month)
        }.reduce(0) { $0 + $1.bytes }
    }

    static func seasonMedal(_ bytes: Int64) -> (String, String, Color)? {
        let gb: Int64 = 1_073_741_824
        if bytes >= 50 * gb { return ("DIAMANTE", "diamond.fill", Color(red: 0.6, green: 0.95, blue: 1)) }
        if bytes >= 20 * gb { return ("OURO", "medal.fill", Color(red: 1, green: 0.8, blue: 0.2)) }
        if bytes >= 5 * gb { return ("PRATA", "medal.fill", Color(white: 0.8)) }
        if bytes >= gb { return ("BRONZE", "medal.fill", Color(red: 0.8, green: 0.5, blue: 0.25)) }
        return nil
    }

    static let rareList: [(id: String, title: String, hint: String, symbol: String)] = [
        ("newyear", "Faxina de Ano Novo", "Limpe no dia 1º de janeiro.", "sparkles"),
        ("friday13", "Sexta-feira 13", "Limpe numa sexta-feira 13.", "moon.haze.fill"),
        ("threeam", "Hacker das 3h", "Limpe entre 3h e 4h da manhã.", "terminal.fill"),
        ("streak30", "Maratonista", "Ofensiva de 30 dias.", "flame.fill"),
        ("allmissions7", "Disciplina de ferro", "Cumpra todas as missões do dia.", "checkmark.seal.fill"),
        ("legend", "Lenda Turbo", "Chegue à patente máxima.", "crown.fill"),
    ]

    private func checkRareTrophies() {
        var got = Set(rareTrophies)
        let now = Date()
        let cal = Calendar.current
        let c = cal.dateComponents([.day, .month, .weekday, .hour], from: now)
        if c.day == 1 && c.month == 1 { got.insert("newyear") }
        if c.day == 13 && c.weekday == 6 { got.insert("friday13") }
        if c.hour == 3 { got.insert("threeam") }
        if streak >= 30 { got.insert("streak30") }
        if allDoneToday { got.insert("allmissions7") }
        if Unlocks.level() >= 7 { got.insert("legend") }
        let fresh = got.subtracting(rareTrophies)
        if !fresh.isEmpty {
            rareTrophies = Array(got)
            d.set(rareTrophies, forKey: "rareTrophies")
            if let id = fresh.first, let t = Self.rareList.first(where: { $0.id == id }) {
                HUDCenter.shared.show("TROFÉU RARO", t.title, symbol: t.symbol)
                achievements?.addBonus(250)
            }
        }
    }
}

// MARK: - Painel de missões (Fliperama e Início)

struct MissionsPanel: View {
    let theme: Theme
    @ObservedObject var game = GameStore.shared
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "scope").foregroundColor(theme.secondary)
                Text("MISSÕES DO DIA").font(.mono(11, .black)).foregroundColor(theme.secondary)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundColor(.orange)
                    Text("\(game.streak)").font(.mono(12, .black)).foregroundColor(theme.text)
                }
                .help("Ofensiva: \(game.streak) dias seguidos (recorde \(game.bestStreak))")
            }
            ForEach(game.missions) { m in
                let done = game.doneToday.contains(m.id)
                HStack(spacing: 10) {
                    Image(systemName: done ? "checkmark.circle.fill" : m.symbol)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(done ? theme.primary : theme.dim)
                        .frame(width: 20)
                    Text(m.title)
                        .font(.mono(compact ? 10 : 11, done ? .bold : .regular))
                        .foregroundColor(done ? theme.primary : theme.text)
                        .strikethrough(done, color: theme.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("+\(m.xp)").font(.mono(9, .bold)).foregroundColor(theme.dim)
                }
            }
        }
        .padding(14)
        .neonPanel(theme, color: theme.secondary, glow: false)
        .onAppear { game.refreshDay() }
    }
}

/// Fliperama 3.0: baú, ofensiva, recordes com iniciais e temporada.
struct GamePanels: View {
    let theme: Theme
    @ObservedObject var game = GameStore.shared
    @EnvironmentObject var history: HistoryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                MissionsPanel(theme: theme).frame(maxWidth: .infinity)
                chestCard.frame(maxWidth: .infinity)
            }
            HStack(alignment: .top, spacing: 14) {
                highScoreTable.frame(maxWidth: .infinity)
                seasonCard.frame(maxWidth: .infinity)
            }
        }
    }

    private var chestCard: some View {
        VStack(spacing: 10) {
            ChestSprite(theme: theme, open: false, size: 70)
            Text(game.chests == 0 ? "NENHUM BAÚ" : "\(game.chests) BAÚ\(game.chests > 1 ? "S" : "") PARA ABRIR")
                .font(.mono(12, .black)).foregroundColor(theme.text)
            Text("Ganhe subindo de nível, completando as missões do dia e mantendo a ofensiva.")
                .font(.mono(9)).foregroundColor(theme.dim).multilineTextAlignment(.center)
            Button { game.openChest() } label: { Label("ABRIR", systemImage: "sparkles") }
                .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                .disabled(game.chests == 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .neonPanel(theme, color: Color.yellow, glow: game.chests > 0)
    }

    private var highScoreTable: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("HIGH SCORES").font(.mono(13, .black)).foregroundColor(theme.primary).neonGlow(theme.primary, radius: 4)
                Spacer()
                Text("INICIAIS").font(.mono(9)).foregroundColor(theme.dim)
                TextField("MIC", text: $game.initials)
                    .textFieldStyle(.plain)
                    .font(.mono(12, .black))
                    .foregroundColor(theme.secondary)
                    .frame(width: 44)
                    .padding(4)
                    .background(RoundedRectangle(cornerRadius: 4).stroke(theme.secondary.opacity(0.6)))
            }
            if game.highScores.isEmpty {
                Text("Faça uma limpeza para entrar no placar!").font(.mono(10)).foregroundColor(theme.dim).padding(.vertical, 8)
            }
            ForEach(Array(game.highScores.enumerated()), id: \.element.id) { i, s in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", i + 1)).font(.mono(12, .black)).foregroundColor(i == 0 ? Color.yellow : theme.dim)
                    Text(s.initials).font(.mono(12, .black)).foregroundColor(theme.secondary).frame(width: 40, alignment: .leading)
                    Text(formatBytes(s.bytes)).font(.mono(12, .bold)).foregroundColor(theme.text)
                    Spacer()
                    Text(formatDate(s.date)).font(.mono(9)).foregroundColor(theme.dim)
                }
            }
        }
        .padding(14)
        .neonPanel(theme, glow: false)
    }

    private var seasonCard: some View {
        let freed = game.seasonFreed(history)
        let medal = GameStore.seasonMedal(freed)
        return VStack(alignment: .leading, spacing: 8) {
            Text(game.seasonName.uppercased()).font(.mono(12, .black)).foregroundColor(theme.secondary)
            HStack(spacing: 10) {
                Image(systemName: medal?.1 ?? "medal")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(medal?.2 ?? theme.dim)
                    .neonGlow(medal?.2 ?? .clear, radius: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(medal?.0 ?? "SEM MEDALHA AINDA").font(.mono(13, .black)).foregroundColor(theme.text)
                    Text("\(formatBytes(freed)) liberados neste mês").font(.mono(10)).foregroundColor(theme.dim)
                    Text("Bronze 1 GB · Prata 5 GB · Ouro 20 GB · Diamante 50 GB").font(.mono(8)).foregroundColor(theme.dim)
                }
            }
            Text("TROFÉUS RAROS").font(.mono(10, .bold)).foregroundColor(theme.dim).padding(.top, 4)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 8)], spacing: 8) {
                ForEach(GameStore.rareList, id: \.id) { t in
                    let have = game.rareTrophies.contains(t.id)
                    Image(systemName: have ? t.symbol : "lock.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(have ? Color.yellow : theme.dim.opacity(0.5))
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.panel))
                        .neonGlow(have ? Color.yellow : .clear, radius: 5)
                        .help(t.title + ": " + t.hint)
                }
            }
        }
        .padding(14)
        .neonPanel(theme, color: theme.secondary, glow: false)
    }
}

// MARK: - Baú animado

struct ChestSprite: View {
    let theme: Theme
    let open: Bool
    var size: CGFloat = 80

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, sz in
                let w = sz.width, h = sz.height
                let shake = open ? 0 : CGFloat(sin(t * 18)) * (Int(t) % 3 == 0 ? 2 : 0)
                let gold = Color(red: 1, green: 0.78, blue: 0.2)
                let wood = Color(red: 0.55, green: 0.3, blue: 0.12)
                // Corpo
                let body = CGRect(x: w * 0.1 + shake, y: h * 0.45, width: w * 0.8, height: h * 0.45)
                ctx.fill(Path(roundedRect: body, cornerRadius: 4), with: .color(wood))
                ctx.stroke(Path(roundedRect: body, cornerRadius: 4), with: .color(gold), lineWidth: 3)
                // Tampa
                var lid = Path()
                let lidY = open ? h * 0.12 : h * 0.25
                lid.addRoundedRect(in: CGRect(x: w * 0.1 + shake, y: lidY, width: w * 0.8, height: h * 0.22), cornerSize: CGSize(width: 8, height: 8))
                ctx.fill(lid, with: .color(wood.opacity(0.9)))
                ctx.stroke(lid, with: .color(gold), lineWidth: 3)
                // Fechadura
                ctx.fill(Path(CGRect(x: w * 0.45 + shake, y: h * 0.42, width: w * 0.1, height: h * 0.14)), with: .color(gold))
                if open {
                    // Brilho saindo do baú
                    for i in 0..<10 {
                        let a = Double(i) / 10 * .pi + t * 0.8
                        var ray = Path()
                        ray.move(to: CGPoint(x: w / 2, y: h * 0.45))
                        ray.addLine(to: CGPoint(x: w / 2 + CGFloat(cos(a)) * w * 0.6, y: h * 0.45 - CGFloat(abs(sin(a))) * h * 0.6))
                        ctx.stroke(ray, with: .color(gold.opacity(0.5)), lineWidth: 3)
                    }
                }
            }
            .frame(width: size, height: size)
            .neonGlow(Color.yellow, radius: open ? 12 : 4)
        }
    }
}

struct ChestOverlay: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var game = GameStore.shared

    var body: some View {
        if let prize = game.openingChest {
            let theme = app.theme
            ZStack {
                Color.black.opacity(0.75).ignoresSafeArea()
                ConfettiView(colors: [theme.primary, theme.secondary, theme.accent, Color.yellow])
                VStack(spacing: 16) {
                    ChestSprite(theme: theme, open: true, size: 150)
                    Text("BAÚ ABERTO!").font(.mono(26, .black)).foregroundColor(Color.yellow).neonGlow(Color.yellow, radius: 8)
                    HStack(spacing: 10) {
                        Image(systemName: prize.symbol).font(.system(size: 26, weight: .bold)).foregroundColor(theme.secondary)
                        Text(prize.title).font(.mono(18, .black)).foregroundColor(theme.text)
                    }
                    Button("PEGAR PRÊMIO") { withAnimation { game.openingChest = nil } }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
                }
                .padding(40)
            }
            .transition(.opacity)
        }
    }
}

/// Placa de recorde quebrado (V7).
struct RecordBannerOverlay: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var game = GameStore.shared

    var body: some View {
        if let r = game.record {
            let theme = app.theme
            VStack(spacing: 10) {
                Text("NOVO RECORDE!")
                    .font(.mono(34, .black))
                    .foregroundColor(Color.yellow)
                    .neonGlow(Color.yellow, radius: 10)
                SevenSegmentText(text: formatBytes(r.bytes).replacingOccurrences(of: ",", with: "."), color: theme.secondary, height: 40)
                Text("\(r.initials) · \(formatDate(r.date))").font(.mono(13, .bold)).foregroundColor(theme.text)
            }
            .padding(30)
            .neonPanel(theme, color: Color.yellow, glow: true)
            .rotationEffect(.degrees(-4))
            .transition(.scale.combined(with: .opacity))
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { withAnimation { game.record = nil } }
            }
            .onTapGesture { withAnimation { game.record = nil } }
        }
    }
}
