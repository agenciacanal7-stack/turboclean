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

    init() {
        let d = UserDefaults.standard
        announced = Set(d.stringArray(forKey: "achievementsAnnounced") ?? [])
        lastLevel = d.integer(forKey: "lastLevel")
    }

    /// Liga às ações do histórico: XP e conquistas saem dele.
    func attach(_ history: HistoryStore) {
        let first = UserDefaults.standard.object(forKey: "achievementsAnnounced") == nil
        recompute(history.entries, silent: first)
        history.onAdd = { [weak self, weak history] _ in
            guard let self = self, let history = history else { return }
            self.recompute(history.entries, silent: false)
        }
    }

    func isUnlocked(_ kind: ThemeKind) -> Bool {
        guard let a = kind.unlockedBy else { return true }
        return unlocked.contains(a)
    }

    var info: LevelInfo { Self.levelInfo(xp) }

    static func levelInfo(_ xp: Int) -> LevelInfo {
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
        total += got.count * 100
        xp = total
        unlocked = got

        let fresh = got.filter { !announced.contains($0.rawValue) }
        announced.formUnion(got.map { $0.rawValue })
        UserDefaults.standard.set(Array(announced), forKey: "achievementsAnnounced")
        let level = Self.levelInfo(total).level
        if !silent {
            if let a = fresh.first {
                toast = a
                SoundFX.shared.play(.success)
                MascotVoice.shared.say("Conquista liberada: \(a.title)!")
            } else if lastLevel > 0, level > lastLevel {
                levelUp = level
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

enum VoiceMode: String, CaseIterable, Identifiable {
    case jarvis, robot
    var id: String { rawValue }
    var label: String { self == .jarvis ? "Jarvis (natural)" : "Robozinho (moderno)" }
    var symbol: String { self == .jarvis ? "person.wave.2.fill" : "cpu" }
}

/// Voz do robô (opcional, desligada por padrão).
/// Jarvis: a voz mais natural instalada no Mac, calma, com um leve eco de "sala".
/// Robozinho: voz natural com um brilho metálico leve e tom mais alto, sem ficar forçado.
@MainActor
final class MascotVoice {
    static let shared = MascotVoice()
    private let synth = AVSpeechSynthesizer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    private let metal = AVAudioUnitDelay()
    private let room = AVAudioUnitReverb()
    private var connectedFormat: AVAudioFormat?
    private var pending: [AVAudioPCMBuffer] = []
    private var generation = 0

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "mascotVoice") }
        set { UserDefaults.standard.set(newValue, forKey: "mascotVoice") }
    }

    var mode: VoiceMode {
        get { VoiceMode(rawValue: UserDefaults.standard.string(forKey: "voiceMode") ?? "") ?? .jarvis }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "voiceMode") }
    }

    /// A melhor voz em português instalada (Premium > Melhorada > comum). Jarvis prefere voz masculina.
    var bestVoice: AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "pt-BR" }
        let wantMale = mode == .jarvis
        return voices.max { a, b in score(a, wantMale) < score(b, wantMale) } ?? AVSpeechSynthesisVoice(language: "pt-BR")
    }

    /// true se só tem a voz básica (vale baixar uma voz Premium/Melhorada).
    var onlyBasicVoice: Bool { (bestVoice?.quality.rawValue ?? 1) <= 1 }

    private func score(_ v: AVSpeechSynthesisVoice, _ wantMale: Bool) -> Int {
        var s = v.quality.rawValue * 10
        if wantMale && v.gender == .male { s += 3 }
        if v.name.lowercased().contains("eloquence") || v.identifier.lowercased().contains("eloquence") { s -= 20 }
        return s
    }

    private init() {
        engine.attach(player)
        engine.attach(pitch)
        engine.attach(metal)
        engine.attach(room)
    }

    func say(_ text: String, force: Bool = false) {
        guard enabled || force else { return }
        generation += 1
        let gen = generation
        synth.stopSpeaking(at: .immediate)
        player.stop()
        pending = []
        let u = AVSpeechUtterance(string: text)
        u.voice = bestVoice
        switch mode {
        case .jarvis:
            u.rate = 0.47
            u.pitchMultiplier = 0.95
            u.postUtteranceDelay = 0.1
        case .robot:
            u.rate = 0.52
            u.pitchMultiplier = 1.1
        }
        synth.write(u) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            DispatchQueue.main.async {
                guard let self = self, gen == self.generation else { return }
                if pcm.frameLength == 0 {
                    self.play(self.pending)
                    self.pending = []
                } else {
                    self.pending.append(pcm)
                }
            }
        }
    }

    private func configure(_ format: AVAudioFormat) {
        engine.stop()
        engine.disconnectNodeOutput(player)
        engine.disconnectNodeOutput(pitch)
        engine.disconnectNodeOutput(metal)
        engine.disconnectNodeOutput(room)
        engine.connect(player, to: pitch, format: format)
        engine.connect(pitch, to: metal, format: format)
        engine.connect(metal, to: room, format: format)
        engine.connect(room, to: engine.mainMixerNode, format: format)
        connectedFormat = format
    }

    private func play(_ buffers: [AVAudioPCMBuffer]) {
        guard let first = buffers.first else { return }
        if connectedFormat != first.format { configure(first.format) }
        switch mode {
        case .jarvis:
            pitch.pitch = -60
            pitch.rate = 1
            metal.wetDryMix = 0
            room.loadFactoryPreset(.mediumRoom)
            room.wetDryMix = 14
        case .robot:
            pitch.pitch = 280
            pitch.rate = 1.04
            metal.delayTime = 0.009
            metal.feedback = 55
            metal.lowPassCutoff = 9000
            metal.wetDryMix = 32
            room.loadFactoryPreset(.smallRoom)
            room.wetDryMix = 6
        }
        if !engine.isRunning { try? engine.start() }
        for b in buffers { player.scheduleBuffer(b, completionHandler: nil) }
        player.play()
    }

    func openVoiceDownloads() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?SpeakableItems") {
            NSWorkspace.shared.open(url)
        }
    }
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
                let body = theme.primary
                let dark = theme.background
                let accent = theme.secondary
                // Antena
                let blink = Int(t * 3) % 2 == 0
                cell(7, 0, blink ? accent : accent.opacity(0.4), w: 2)
                cell(7, 1, body.opacity(0.7), w: 2)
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
    @EnvironmentObject var app: AppState
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var achievements: AchievementStore
    @State private var monthOffset = 0
    @State private var exportMessage: String?
    @AppStorage("robotOutfit") private var robotOutfit = RobotOutfit.none.rawValue

    var body: some View {
        let theme = app.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    ScreenHeader(theme: theme, title: "Fliperama", subtitle: "Conquistas, skins e ficha de missão", symbol: "gamecontroller.fill")
                    HelpButton(theme: theme, text: "Cada limpeza, organização ou desinstalação dá XP. Juntando XP você sobe de nível. As conquistas liberam skins novas (Matrix, Tron e TV de Tubo). A ficha de missão resume o mês e pode ser salva como imagem.")
                }

                // Nível
                HStack(spacing: 20) {
                    RobotSprite(theme: theme, mood: .happy, size: 86)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("NÍVEL \(achievements.info.level)").font(.mono(28, .black)).foregroundColor(theme.primary).neonGlow(theme.primary, radius: 6)
                        XPBar(theme: theme).frame(maxWidth: 420)
                    }
                    Spacer()
                }
                .padding(18)
                .neonPanel(theme, glow: true)

                // Placar
                HStack(spacing: 14) {
                    scoreCard(theme, "externaldrive.fill.badge.minus", formatBytes(history.totalFreed), "LIBERADOS")
                    scoreCard(theme, "sparkles", "\(history.entries.filter { $0.kind == .clean }.count)", "LIMPEZAS")
                    scoreCard(theme, "trophy.fill", formatBytes(history.entries.filter { $0.kind != .organize }.map(\.bytes).max() ?? 0), "RECORDE")
                    scoreCard(theme, "folder.fill", "\(history.filesOrganized)", "ORGANIZADOS")
                }

                // Conquistas
                sectionTitle(theme, "trophy", "CONQUISTAS \(achievements.unlocked.count)/\(Achievement.allCases.count)")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 12)], spacing: 12) {
                    ForEach(Achievement.allCases) { a in
                        let on = achievements.unlocked.contains(a)
                        VStack(spacing: 8) {
                            Image(systemName: on ? a.symbol : "lock.fill")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundColor(on ? theme.secondary : theme.dim.opacity(0.6))
                                .neonGlow(on ? theme.secondary : .clear, radius: 6)
                            Text(a.title).font(.mono(10, .bold)).foregroundColor(on ? theme.text : theme.dim)
                                .multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 92)
                        .padding(8)
                        .neonPanel(theme, glow: on)
                        .opacity(on ? 1 : 0.6)
                        .help(a.hint + (a.unlocksTheme.map { " Libera a skin \($0.label)." } ?? ""))
                    }
                }

                // Skins
                sectionTitle(theme, "paintpalette", "SKINS")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(ThemeKind.allCases) { kind in
                        SkinTile(kind: kind, current: app.themeKind == kind, locked: !achievements.isUnlocked(kind)) {
                            SoundFX.shared.play(.whoosh)
                            withAnimation { app.themeKind = kind }
                        }
                    }
                }

                // Roupas do robô
                sectionTitle(theme, "tshirt", "GUARDA-ROUPA DO ROBÔ")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 12) {
                    ForEach(RobotOutfit.allCases) { outfit in
                        let locked = achievements.info.level < outfit.level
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
                                Text(outfit.label).font(.mono(10, .bold)).foregroundColor(robotOutfit == outfit.rawValue ? theme.primary : theme.text)
                                if locked { Text("Nível \(outfit.level)").font(.mono(9)).foregroundColor(theme.dim) }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(8)
                            .neonPanel(theme, glow: robotOutfit == outfit.rawValue)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Ficha de missão
                HStack {
                    sectionTitle(theme, "doc.text.magnifyingglass", "FICHA DE MISSÃO")
                    Spacer()
                    Button { monthOffset += 1 } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(NeonButtonStyle(color: theme.primary))
                    Text(monthTitle(monthOffset).uppercased()).font(.mono(12, .bold)).foregroundColor(theme.text).frame(minWidth: 140)
                    Button { monthOffset = max(0, monthOffset - 1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(NeonButtonStyle(color: theme.primary))
                        .disabled(monthOffset == 0)
                    Button { export(theme) } label: { Label("Salvar imagem", systemImage: "square.and.arrow.down") }
                        .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                }
                MissionReportCard(theme: theme, month: monthTitle(monthOffset), stats: MonthStats(entries: entries(monthOffset)), level: achievements.info)
                    .frame(maxWidth: 640)
                if let exportMessage {
                    Text(exportMessage).font(.mono(11)).foregroundColor(theme.dim)
                }
            }
            .padding(28)
        }
    }

    private func scoreCard(_ theme: Theme, _ symbol: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 22, weight: .bold)).foregroundColor(theme.primary)
            Text(value).font(.mono(18, .black)).foregroundColor(theme.text).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.mono(9, .bold)).foregroundColor(theme.dim)
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .neonPanel(theme, glow: false)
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
                if locked, let a = kind.unlockedBy {
                    Text(a.hint).font(.mono(9)).foregroundColor(theme.dim).multilineTextAlignment(.center).lineLimit(2)
                }
            }
            .padding(10)
            .neonPanel(theme, glow: current)
        }
        .buttonStyle(.plain)
        .help(locked ? "Bloqueada: \(kind.unlockedBy?.hint ?? "")" : "Usar a skin \(kind.label)")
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
