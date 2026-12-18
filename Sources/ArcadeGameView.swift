import SwiftUI

// MARK: - Minigame "Caça ao Lixo" (30 segundos)

@MainActor
final class TrashHunterEngine: ObservableObject {
    enum Phase { case ready, playing, gameOver }

    enum TargetKind {
        case cache, log, bug, turbo, safe

        var label: String {
            switch self {
            case .cache: return "CACHE"
            case .log: return "LOG"
            case .bug: return "VÍRUS"
            case .turbo: return "TURBO +3s"
            case .safe: return "ARQUIVO"
            }
        }

        var symbol: String {
            switch self {
            case .cache: return "externaldrive.badge.minus"
            case .log: return "doc.text.fill"
            case .bug: return "ant.fill"
            case .turbo: return "bolt.fill"
            case .safe: return "lock.shield.fill"
            }
        }

        var points: Int {
            switch self {
            case .cache: return 10
            case .log: return 15
            case .bug: return 25
            case .turbo: return 50
            case .safe: return -15
            }
        }

        var radius: CGFloat {
            switch self {
            case .bug, .turbo: return 25
            default: return 29
            }
        }

        var speedRange: ClosedRange<CGFloat> {
            switch self {
            case .cache: return 75...120
            case .log: return 95...140
            case .bug: return 135...195
            case .turbo: return 145...205
            case .safe: return 80...125
            }
        }

        func color(_ theme: Theme) -> Color {
            switch self {
            case .cache: return Color.yellow
            case .log: return Color.orange
            case .bug: return theme.danger
            case .turbo: return theme.secondary
            case .safe: return Color.green
            }
        }
    }

    struct Target: Identifiable {
        let id = UUID()
        let kind: TargetKind
        var x: CGFloat
        var y: CGFloat
        var speed: CGFloat
        var drift: CGFloat
        var phase: CGFloat
    }

    struct LaserBeam: Identifiable {
        let id = UUID()
        let from: CGPoint
        let to: CGPoint
        let color: Color
        var life: Double
    }

    struct FloatingPop: Identifiable {
        let id = UUID()
        let text: String
        let color: Color
        var x: CGFloat
        var y: CGFloat
        var life: Double
    }

    @Published var phase: Phase = .ready
    @Published var score = 0
    @Published var combo = 0
    @Published var timeLeft: Double = 30.0
    @Published var robotX: CGFloat = 320
    @Published var targets: [Target] = []
    @Published var lasers: [LaserBeam] = []
    @Published var pops: [FloatingPop] = []
    @Published var lastSummary: (coins: Int, bossDamage: Int64, newRecord: Bool)?

    private var timer: Timer?
    private var spawnAccumulator: Double = 0
    private var playSize: CGSize = CGSize(width: 640, height: 420)
    private let dt: Double = 1.0 / 60.0

    var multiplier: Int {
        if combo >= 12 { return 5 }
        if combo >= 7 { return 3 }
        if combo >= 3 { return 2 }
        return 1
    }

    func updateSize(_ size: CGSize) {
        guard size.width > 100, size.height > 100 else { return }
        playSize = size
        if phase == .ready {
            robotX = size.width / 2
        } else {
            robotX = min(max(44, robotX), size.width - 44)
        }
    }

    func start() {
        stopTimer()
        score = 0
        combo = 0
        timeLeft = 30.0
        targets = []
        lasers = []
        pops = []
        lastSummary = nil
        spawnAccumulator = 0
        robotX = playSize.width / 2
        phase = .playing
        SoundFX.shared.play(.boot)

        timer = Timer.scheduledTimer(withTimeInterval: dt, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    func stop() {
        stopTimer()
        phase = .ready
        targets = []
        lasers = []
        pops = []
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard phase == .playing else { return }
        timeLeft = max(0, timeLeft - dt)
        if timeLeft <= 0 {
            finishGame()
            return
        }

        // Velocidade de spawn sobe gradualmente conforme o tempo passa
        let intensity = 1.0 + (30.0 - min(30.0, timeLeft)) / 25.0
        let spawnInterval = max(0.32, 0.72 / intensity)
        spawnAccumulator += dt
        if spawnAccumulator >= spawnInterval {
            spawnAccumulator = 0
            spawnTarget(speedBoost: CGFloat(intensity))
        }

        // Move alvos
        var nextTargets: [Target] = []
        for var t in targets {
            t.y += t.speed * CGFloat(dt)
            t.phase += CGFloat(dt) * 2.5
            t.x += sin(t.phase) * t.drift * CGFloat(dt)
            t.x = min(max(t.kind.radius + 10, t.x), playSize.width - t.kind.radius - 10)
            if t.y < playSize.height + 36 {
                nextTargets.append(t)
            }
        }
        targets = nextTargets

        // Atualiza lasers e popups
        lasers = lasers.compactMap { l in
            var copy = l
            copy.life -= dt * 5.0
            return copy.life > 0 ? copy : nil
        }
        pops = pops.compactMap { p in
            var copy = p
            copy.y -= CGFloat(dt) * 48
            copy.life -= dt * 1.4
            return copy.life > 0 ? copy : nil
        }
    }

    private func spawnTarget(speedBoost: CGFloat) {
        let roll = Int.random(in: 1...100)
        let kind: TargetKind
        switch roll {
        case 1...40: kind = .cache
        case 41...64: kind = .log
        case 65...82: kind = .bug
        case 83...92: kind = .safe
        default: kind = .turbo
        }
        let margin: CGFloat = kind.radius + 18
        let x = CGFloat.random(in: margin...max(margin + 1, playSize.width - margin))
        let baseSpeed = CGFloat.random(in: kind.speedRange)
        let drift: CGFloat = (kind == .bug || kind == .turbo) ? CGFloat.random(in: 24...55) : CGFloat.random(in: 0...14)
        targets.append(Target(kind: kind, x: x, y: -kind.radius, speed: baseSpeed * speedBoost, drift: drift, phase: CGFloat.random(in: 0...6.28)))
    }

    func shoot(at point: CGPoint, theme: Theme) {
        guard phase == .playing else { return }
        robotX = min(max(44, point.x), playSize.width - 44)
        let origin = CGPoint(x: robotX, y: playSize.height - 54)

        // Procura o alvo mais próximo do clique (com hitbox generosa para ficar divertido)
        var hitIndex: Int?
        var bestDist: CGFloat = .greatestFiniteMagnitude
        for (i, t) in targets.enumerated() {
            let d = hypot(point.x - t.x, point.y - t.y)
            if d <= t.kind.radius + 20, d < bestDist {
                bestDist = d
                hitIndex = i
            }
        }

        if let idx = hitIndex {
            let hit = targets.remove(at: idx)
            lasers.append(LaserBeam(from: origin, to: CGPoint(x: hit.x, y: hit.y), color: hit.kind.color(theme), life: 1.0))

            if hit.kind == .safe {
                combo = 0
                score = max(0, score + hit.kind.points)
                SoundFX.shared.play(.error)
                pops.append(FloatingPop(text: "OPS! ARQUIVO -15", color: theme.danger, x: hit.x, y: hit.y, life: 1.0))
            } else {
                combo += 1
                let gained = hit.kind.points * multiplier
                score += gained
                if hit.kind == .turbo {
                    timeLeft = min(45, timeLeft + 3.0)
                    SoundFX.shared.play(.turbo)
                    pops.append(FloatingPop(text: "+\(gained) · +3s!", color: theme.secondary, x: hit.x, y: hit.y, life: 1.0))
                } else {
                    SoundFX.shared.play(.zap)
                    let label = multiplier > 1 ? "+\(gained) (x\(multiplier))" : "+\(gained)"
                    pops.append(FloatingPop(text: label, color: hit.kind.color(theme), x: hit.x, y: hit.y, life: 1.0))
                }
            }
        } else {
            // Tiro no vazio quebra o combo suavemente
            combo = 0
            lasers.append(LaserBeam(from: origin, to: point, color: theme.primary.opacity(0.65), life: 0.7))
            SoundFX.shared.play(.click)
        }
    }

    private func finishGame() {
        stopTimer()
        phase = .gameOver
        let result = GameStore.shared.recordMinigameResult(score: score)
        lastSummary = (result.coinsEarned, result.bossDamage, result.newRecord)
        SoundFX.shared.play(result.newRecord ? .turbo : .success)
    }
}

struct ArcadeGameView: View {
    let theme: Theme
    @StateObject private var engine = TrashHunterEngine()
    @ObservedObject private var game = GameStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Placar superior do gabinete
            HStack(spacing: 14) {
                hudBox("TEMPO", String(format: "%02ds", Int(ceil(engine.timeLeft))), engine.timeLeft <= 6 && engine.phase == .playing ? theme.danger : theme.primary)
                hudBox("PONTOS", "\(engine.score)", theme.secondary)
                hudBox("COMBO", "x\(engine.multiplier)", engine.multiplier >= 3 ? Color.yellow : theme.accent)
                hudBox("RECORDE", "\(game.minigameBestScore)", Color.yellow)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("FICHAS DE HOJE").font(.mono(9, .bold)).foregroundColor(theme.dim)
                    Text("\(game.minigameCoinsToday)/\(GameStore.dailyMinigameCoinCap)")
                        .font(.arcade(13, .heavy)).foregroundColor(theme.text)
                }
            }

            // Tela do gabinete interativo
            GeometryReader { geo in
                ZStack {
                    // Fundo espacial retrô
                    LinearGradient(colors: [theme.background, theme.panel.opacity(0.95)], startPoint: .top, endPoint: .bottom)
                    ScanlinesOverlay().opacity(0.35)

                    // Lasers desenhados no Canvas
                    Canvas { ctx, _ in
                        for beam in engine.lasers {
                            var p = Path()
                            p.move(to: beam.from)
                            p.addLine(to: beam.to)
                            ctx.stroke(p, with: .color(beam.color.opacity(beam.life)), lineWidth: 4)
                            ctx.stroke(p, with: .color(Color.white.opacity(beam.life * 0.85)), lineWidth: 1.5)
                        }
                    }
                    .allowsHitTesting(false)

                    // Alvos caindo
                    ForEach(engine.targets) { t in
                        targetNode(t)
                            .position(x: t.x, y: t.y)
                            .allowsHitTesting(false)
                    }

                    // Popups de pontuação
                    ForEach(engine.pops) { pop in
                        Text(pop.text)
                            .font(.arcade(13, .heavy))
                            .foregroundColor(pop.color)
                            .shadow(color: .black, radius: 3)
                            .opacity(pop.life)
                            .position(x: pop.x, y: pop.y)
                            .allowsHitTesting(false)
                    }

                    // Robô atirador na base
                    RobotSprite(theme: theme, mood: engine.phase == .playing ? .eating : .happy, size: 64)
                        .position(x: engine.robotX, y: geo.size.height - 38)
                        .allowsHitTesting(false)

                    // Área clicável de disparo
                    if engine.phase == .playing {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onEnded { value in
                                        engine.shoot(at: value.location, theme: theme)
                                    }
                            )
                    }

                    // Tela inicial
                    if engine.phase == .ready {
                        readyOverlay
                    }

                    // Tela de fim de partida
                    if engine.phase == .gameOver {
                        gameOverOverlay
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.primary.opacity(0.75), lineWidth: 2))
                .onAppear { engine.updateSize(geo.size) }
                .onChange(of: geo.size) { newSize in engine.updateSize(newSize) }
            }
            .frame(height: 430)

            // Legenda rápida
            HStack(spacing: 14) {
                legendChip("CACHE +10", .yellow)
                legendChip("LOG +15", .orange)
                legendChip("VÍRUS +25", theme.danger)
                legendChip("TURBO +50 / +3s", theme.secondary)
                legendChip("ARQUIVO (NÃO ATIRE)", .green)
                Spacer()
            }
        }
        .padding(16)
        .neonPanel(theme, color: theme.primary, glow: true)
        .onDisappear { engine.stop() }
    }

    private func targetNode(_ t: TrashHunterEngine.Target) -> some View {
        let c = t.kind.color(theme)
        return VStack(spacing: 2) {
            ZStack {
                Circle()
                    .fill(c.opacity(0.22))
                    .frame(width: t.kind.radius * 2, height: t.kind.radius * 2)
                    .overlay(Circle().stroke(c, lineWidth: 2))
                Image(systemName: t.kind.symbol)
                    .font(.system(size: t.kind.radius * 0.72, weight: .bold))
                    .foregroundColor(c)
            }
            .shadow(color: c.opacity(0.65), radius: 6)
            Text(t.kind.label)
                .font(.mono(8, .black))
                .foregroundColor(c)
        }
    }

    private var readyOverlay: some View {
        VStack(spacing: 14) {
            Text("CAÇA AO LIXO")
                .font(.mono(28, .black))
                .foregroundColor(theme.primary)
                .neonGlow(theme.primary, radius: 8)
            Text("Clique nos blocos de cache, logs e vírus para disparar o laser.\nEvite os escudos verdes (arquivos importantes) e acumule combos!")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(theme.text)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Text("Cada partida dá Fichas para a Loja e causa dano no Chefão da Semana.")
                .font(.mono(11, .bold))
                .foregroundColor(theme.secondary)
            Button {
                engine.start()
            } label: {
                Label("INICIAR PARTIDA (30s)", systemImage: "play.fill")
            }
            .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true, big: true))
        }
        .padding(28)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.background.opacity(0.88)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.primary.opacity(0.6), lineWidth: 1.5))
    }

    private var gameOverOverlay: some View {
        VStack(spacing: 12) {
            if engine.lastSummary?.newRecord == true {
                Pill("NOVO RECORDE!", color: .yellow)
            }
            Text("FIM DE JOGO!")
                .font(.mono(26, .black))
                .foregroundColor(theme.secondary)
                .neonGlow(theme.secondary, radius: 8)
            Text("\(engine.score) PONTOS")
                .font(.arcade(30, .heavy))
                .foregroundColor(theme.text)
            if let s = engine.lastSummary {
                HStack(spacing: 16) {
                    Label("+\(s.coins) fichas", systemImage: "bitcoinsign.circle.fill")
                        .font(.mono(12, .bold)).foregroundColor(.yellow)
                    Label("-\(formatBytes(s.bossDamage)) no Chefão", systemImage: "flame.fill")
                        .font(.mono(12, .bold)).foregroundColor(theme.danger)
                }
            }
            Button {
                engine.start()
            } label: {
                Label("JOGAR DE NOVO", systemImage: "arrow.clockwise")
            }
            .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true, big: true))
            .padding(.top, 4)
        }
        .padding(28)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.background.opacity(0.92)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.secondary.opacity(0.75), lineWidth: 1.5))
    }

    private func hudBox(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.mono(9, .bold)).foregroundColor(theme.dim)
            Text(value).font(.arcade(18, .heavy)).foregroundColor(color)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.background.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.45), lineWidth: 1))
    }

    private func legendChip(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.mono(9, .bold)).foregroundColor(theme.dim)
        }
    }
}
