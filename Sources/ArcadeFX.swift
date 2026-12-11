import SwiftUI
import AppKit
import AVFoundation

// MARK: - X2: números de fliperama (7 segmentos)

struct SevenSegmentText: View {
    let text: String
    let color: Color
    var height: CGFloat = 30

    // Segmentos: a b c d e f g
    private static let map: [Character: [Bool]] = [
        "0": [true, true, true, true, true, true, false],
        "1": [false, true, true, false, false, false, false],
        "2": [true, true, false, true, true, false, true],
        "3": [true, true, true, true, false, false, true],
        "4": [false, true, true, false, false, true, true],
        "5": [true, false, true, true, false, true, true],
        "6": [true, false, true, true, true, true, true],
        "7": [true, true, true, false, false, false, false],
        "8": [true, true, true, true, true, true, true],
        "9": [true, true, true, true, false, true, true],
        "-": [false, false, false, false, false, false, true],
        "G": [true, false, true, true, true, true, false],
        "b": [false, false, true, true, true, true, true],
        "M": [true, true, true, false, true, true, false],
        "K": [false, true, true, false, true, true, true],
        "B": [false, false, true, true, true, true, true],
        "E": [true, false, false, true, true, true, true],
        "A": [true, true, true, false, true, true, true],
        "P": [true, true, false, false, true, true, true],
        "L": [false, false, false, true, true, true, false],
        " ": [false, false, false, false, false, false, false],
    ]

    var body: some View {
        let chars = Array(text)
        let digitW = height * 0.55
        let gap = height * 0.12
        let dotW = height * 0.22
        let width = chars.reduce(CGFloat(0)) { $0 + (($1 == "." || $1 == ",") ? dotW : digitW + gap) }
        Canvas { ctx, _ in
            var x: CGFloat = 0
            let t = height * 0.11
            for ch in chars {
                if ch == "." || ch == "," {
                    ctx.fill(Path(CGRect(x: x + dotW * 0.15, y: height - t, width: t, height: t)), with: .color(color))
                    x += dotW
                    continue
                }
                let segs = Self.map[ch] ?? Self.map[" "]!
                let w = digitW, h = height, mid = h / 2
                let rects: [CGRect] = [
                    CGRect(x: x + t, y: 0, width: w - 2 * t, height: t),               // a
                    CGRect(x: x + w - t, y: t, width: t, height: mid - 1.5 * t),       // b
                    CGRect(x: x + w - t, y: mid + t / 2, width: t, height: mid - 1.5 * t), // c
                    CGRect(x: x + t, y: h - t, width: w - 2 * t, height: t),           // d
                    CGRect(x: x, y: mid + t / 2, width: t, height: mid - 1.5 * t),     // e
                    CGRect(x: x, y: t, width: t, height: mid - 1.5 * t),               // f
                    CGRect(x: x + t, y: mid - t / 2, width: w - 2 * t, height: t),     // g
                ]
                for (i, r) in rects.enumerated() {
                    let path = Path(roundedRect: r, cornerRadius: t / 2)
                    ctx.fill(path, with: .color(segs[i] ? color : color.opacity(0.08)))
                }
                x += w + gap
            }
        }
        .frame(width: max(1, width), height: height)
        .shadow(color: color.opacity(0.85), radius: height * 0.18)
    }
}

/// "12.4 GB" -> número em 7 segmentos + unidade pequena.
struct ArcadeNumber: View {
    let bytes: Int64?
    let color: Color
    var height: CGFloat = 28

    var body: some View {
        let parts = formatBytes(bytes ?? 0).split(separator: " ")
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            SevenSegmentText(text: bytes == nil ? "---" : String(parts.first ?? "0"), color: color, height: height)
            if bytes != nil, parts.count > 1 {
                Text(String(parts[1])).font(.mono(height * 0.42, .black)).foregroundColor(color)
            }
        }
    }
}

// MARK: - X10: holograma do disco

struct HologramDisk: View {
    let theme: Theme
    let usedFraction: Double
    let junkFraction: Double
    var size: CGFloat = 200

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let flicker = 0.85 + 0.15 * sin(t * 23) * sin(t * 7)
            ZStack {
                // Feixe de luz
                LinearGradient(colors: [theme.primary.opacity(0.0), theme.primary.opacity(0.25)], startPoint: .top, endPoint: .bottom)
                    .mask(Trapezoid().frame(width: size * 0.9, height: size * 0.75))
                    .offset(y: size * 0.12)
                // Base emissora
                Ellipse().stroke(theme.primary.opacity(0.8), lineWidth: 2)
                    .frame(width: size * 0.55, height: size * 0.12)
                    .offset(y: size * 0.48)
                    .neonGlow(theme.primary, radius: 6)
                // Disco girando em 3D
                ZStack {
                    Circle().stroke(theme.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    Circle().trim(from: 0, to: usedFraction)
                        .stroke(theme.accent, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                    Circle().trim(from: max(0, usedFraction - junkFraction), to: usedFraction)
                        .stroke(theme.secondary, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                    Circle().stroke(theme.primary.opacity(0.6), lineWidth: 1).padding(size * 0.12)
                    Circle().stroke(theme.primary.opacity(0.4), lineWidth: 1).padding(size * 0.22)
                    Circle().fill(theme.primary.opacity(0.5)).frame(width: size * 0.08)
                    ForEach(0..<12, id: \.self) { i in
                        Rectangle().fill(theme.primary.opacity(0.5)).frame(width: 1, height: size * 0.05)
                            .offset(y: -size * 0.36).rotationEffect(.degrees(Double(i) * 30))
                    }
                }
                .frame(width: size * 0.8, height: size * 0.8)
                .rotationEffect(.degrees(t * 25))
                .rotation3DEffect(.degrees(62), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .neonGlow(theme.primary, radius: 6)
                // Linhas de varredura do holograma
                Canvas { ctx, sz in
                    var y = CGFloat((t * 30).truncatingRemainder(dividingBy: 4))
                    while y < sz.height {
                        ctx.fill(Path(CGRect(x: 0, y: y, width: sz.width, height: 1)), with: .color(theme.primary.opacity(0.08)))
                        y += 4
                    }
                }
                .allowsHitTesting(false)
            }
            .opacity(flicker)
            .frame(width: size, height: size)
        }
    }
}

private struct Trapezoid: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX - r.width * 0.12, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX + r.width * 0.12, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - X1: Chefão do Lixo

struct BossView: View {
    let theme: Theme
    /// Lixo atual (nil = ainda não analisou).
    let junk: Int64?
    @AppStorage("bossMaxHP") private var maxHP: Double = 0

    var body: some View {
        let hp = junk.map { Double($0) } ?? maxHP
        let fraction = maxHP > 0 ? min(1, hp / maxHP) : (junk == nil ? 1 : 0)
        let defeated = junk != nil && (junk ?? 0) < 50_000_000
        HStack(spacing: 14) {
            BossSprite(theme: theme, defeated: defeated, angry: fraction > 0.6)
                .frame(width: 70, height: 70)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(defeated ? "CHEFÃO DERROTADO!" : "CHEFÃO DO LIXO")
                        .font(.mono(12, .black))
                        .foregroundColor(defeated ? theme.primary : theme.danger)
                    Spacer()
                    ArcadeNumber(bytes: junk, color: theme.danger, height: 16)
                }
                // Barra de vida em blocos
                GeometryReader { geo in
                    let blocks = 20
                    let w = (geo.size.width - CGFloat(blocks - 1) * 2) / CGFloat(blocks)
                    HStack(spacing: 2) {
                        ForEach(0..<blocks, id: \.self) { i in
                            Rectangle()
                                .fill(Double(i) / Double(blocks) < fraction ? (fraction > 0.3 ? theme.danger : Color.yellow) : theme.dim.opacity(0.2))
                                .frame(width: w)
                        }
                    }
                }
                .frame(height: 12)
                .neonGlow(theme.danger, radius: 4)
                .animation(.easeOut(duration: 0.8), value: fraction)
                Text(junk == nil ? "HP ???" : "HP \(Int((fraction * 100).rounded()))%")
                    .font(.mono(9, .bold)).foregroundColor(theme.dim)
            }
        }
        .onAppear { update() }
        .onChange(of: junk) { _ in update() }
    }

    private func update() {
        guard let j = junk else { return }
        if Double(j) > maxHP || maxHP == 0 { maxHP = Double(j) }
        if j < 50_000_000 { maxHP = 0 }
    }
}

struct BossSprite: View {
    let theme: Theme
    let defeated: Bool
    let angry: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, sz in
                let px = sz.width / 14
                let shake: CGFloat = defeated ? 0 : CGFloat(sin(t * (angry ? 30 : 8))) * px * (angry ? 0.4 : 0.15)
                let dy: CGFloat = defeated ? px * 4 : 0
                func cell(_ x: Int, _ y: Int, _ c: Color, w: Int = 1, h: Int = 1) {
                    ctx.fill(Path(CGRect(x: CGFloat(x) * px + shake, y: CGFloat(y) * px + dy, width: CGFloat(w) * px, height: CGFloat(h) * px)), with: .color(c))
                }
                let body = defeated ? theme.dim.opacity(0.5) : theme.danger
                let eye = defeated ? theme.dim : Color.yellow
                // Tampa da lixeira
                cell(3, 1, body, w: 8)
                cell(6, 0, body, w: 2)
                cell(2, 2, body, w: 10)
                if !defeated {
                    // Corpo
                    cell(3, 3, body.opacity(0.85), w: 8, h: 9)
                    cell(4, 4, body.opacity(0.55), w: 1, h: 7)
                    cell(9, 4, body.opacity(0.55), w: 1, h: 7)
                    // Olhos bravos
                    cell(4, 5, eye, w: 2); cell(8, 5, eye, w: 2)
                    if angry { cell(4, 4, theme.background, w: 1); cell(9, 4, theme.background, w: 1) }
                    // Dentes
                    let open = Int(t * 4) % 2 == 0
                    cell(4, 8, theme.background, w: 6, h: open ? 2 : 1)
                    cell(5, 8, .white, w: 1); cell(7, 8, .white, w: 1); cell(9, 8, .white, w: 1)
                    // Pés
                    cell(3, 12, body, w: 2); cell(9, 12, body, w: 2)
                } else {
                    cell(3, 3, body, w: 8, h: 3)
                    cell(4, 4, theme.dim, w: 1); cell(9, 4, theme.dim, w: 1)
                }
            }
        }
    }
}

// MARK: - X5: música chiptune

@MainActor
final class ChiptunePlayer {
    static let shared = ChiptunePlayer()
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private var running = false

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "chiptune") }
        set {
            UserDefaults.standard.set(newValue, forKey: "chiptune")
            newValue ? play() : stop()
        }
    }

    func startIfEnabled() { if enabled { play() } }

    func play() {
        guard !running else { return }
        let rate = 22_050.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        if buffer == nil { buffer = Self.makeSong(rate: rate, format: format) }
        guard let buffer = buffer else { return }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        node.volume = 0.12
        do { try engine.start() } catch { return }
        node.scheduleBuffer(buffer, at: nil, options: .loops)
        node.play()
        running = true
    }

    func stop() {
        guard running else { return }
        node.stop()
        engine.stop()
        running = false
    }

    /// Loop curto em escala menor, estilo synthwave 8-bit (melodia quadrada + baixo triangular).
    private static func makeSong(rate: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        func freq(_ semis: Int) -> Double { 220 * pow(2, Double(semis) / 12) } // A3 = 0
        let melody: [Int?] = [12, nil, 15, 19, 17, nil, 15, 12, 10, nil, 12, 15, 14, nil, 10, 7,
                              12, nil, 15, 19, 22, nil, 19, 17, 15, 17, 15, 12, 10, nil, 12, nil]
        let bass: [Int] = [-12, -12, -16, -16, -19, -19, -14, -14]
        let step = 0.16
        let total = Int(Double(melody.count) * step * rate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)) else { return nil }
        buf.frameLength = AVAudioFrameCount(total)
        guard let out = buf.floatChannelData?[0] else { return nil }
        let stepFrames = Int(step * rate)
        for i in 0..<total {
            let n = i / stepFrames
            let local = Double(i % stepFrames) / rate
            let tt = Double(i) / rate
            var v = 0.0
            if let m = melody[n % melody.count] {
                let env = max(0, 1 - local / step * 0.9)
                let ph = (tt * freq(m)).truncatingRemainder(dividingBy: 1)
                v += (ph < 0.25 ? 0.5 : -0.5) * env * 0.6
            }
            let b = bass[(n / 4) % bass.count]
            let bph = (tt * freq(b)).truncatingRemainder(dividingBy: 1)
            v += (4 * abs(bph - 0.5) - 1) * 0.35
            if n % 4 == 0 && local < 0.03 { v += Double.random(in: -0.3...0.3) } // chimbal
            out[i] = Float(v * 0.6)
        }
        return buf
    }
}

// MARK: - X8: mini gráfico ao vivo no raio da barra de cima

@MainActor
final class MenuBarGraph: ObservableObject {
    @Published private(set) var image: NSImage = MenuBarGraph.render([])
    private var history: [Double] = []
    private var last: (used: UInt64, total: UInt64)?
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    private func tick() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let used = UInt64(info.cpu_ticks.0) + UInt64(info.cpu_ticks.1) + UInt64(info.cpu_ticks.3)
        let total = used + UInt64(info.cpu_ticks.2)
        if let l = last, total > l.total {
            history.append(Double(used - l.used) / Double(total - l.total))
            if history.count > 12 { history.removeFirst(history.count - 12) }
            image = Self.render(history)
        }
        last = (used, total)
    }

    static func render(_ values: [Double]) -> NSImage {
        let size = NSSize(width: 40, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            // Raio
            let bolt = NSBezierPath()
            bolt.move(to: NSPoint(x: 7, y: 17)); bolt.line(to: NSPoint(x: 2, y: 8)); bolt.line(to: NSPoint(x: 6, y: 8))
            bolt.line(to: NSPoint(x: 4, y: 1)); bolt.line(to: NSPoint(x: 11, y: 11)); bolt.line(to: NSPoint(x: 7, y: 11)); bolt.close()
            NSColor.black.setFill(); bolt.fill()
            // Barras
            let vals = Array(repeating: 0.0, count: max(0, 12 - values.count)) + values
            for (i, v) in vals.enumerated() {
                let h = max(1.5, CGFloat(v) * 15)
                NSRect(x: 14 + CGFloat(i) * 2.2, y: 1.5, width: 1.6, height: h).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

// MARK: - X7: ícone do Dock muda de cor conforme a saúde

enum DockIcon {
    @MainActor static func update(score: Double) {
        guard let base = NSImage(named: NSImage.applicationIconName) else { return }
        let color: NSColor = score >= 85 ? NSColor(red: 0, green: 0.95, blue: 1, alpha: 1)
            : score >= 65 ? NSColor(red: 0.3, green: 1, blue: 0.4, alpha: 1)
            : score >= 40 ? NSColor(red: 1, green: 0.8, blue: 0.1, alpha: 1)
            : NSColor(red: 1, green: 0.25, blue: 0.3, alpha: 1)
        let size = NSSize(width: 512, height: 512)
        let img = NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect)
            // Anel de saúde em volta e luz no canto
            let ring = NSBezierPath(roundedRect: rect.insetBy(dx: 22, dy: 22), xRadius: 100, yRadius: 100)
            ring.lineWidth = 16
            color.withAlphaComponent(0.9).setStroke()
            ring.stroke()
            let dot = NSBezierPath(ovalIn: NSRect(x: 370, y: 30, width: 110, height: 110))
            color.setFill(); dot.fill()
            NSColor.black.withAlphaComponent(0.6).setStroke(); dot.lineWidth = 8; dot.stroke()
            let text = "\(Int(score))" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 52, weight: .black),
                .foregroundColor: NSColor.black,
            ]
            let ts = text.size(withAttributes: attrs)
            text.draw(at: NSPoint(x: 425 - ts.width / 2, y: 85 - ts.height / 2), withAttributes: attrs)
            return true
        }
        lastIcon = img
        NSApp.applicationIconImage = img
    }

    @MainActor static var lastIcon: NSImage?

    /// E3: anel de progresso no ícone do Dock durante a limpeza.
    @MainActor static func showProgress(_ fraction: Double) {
        let base = lastIcon ?? NSImage(named: NSImage.applicationIconName)
        let size = NSSize(width: 512, height: 512)
        let f = max(0, min(1, fraction))
        let img = NSImage(size: size, flipped: false) { rect in
            base?.draw(in: rect)
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: 220, startAngle: 0, endAngle: 360)
            track.lineWidth = 34
            NSColor.black.withAlphaComponent(0.55).setStroke()
            track.stroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: 220, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true)
            arc.lineWidth = 26
            arc.lineCapStyle = .round
            NSColor(red: 1, green: 0.2, blue: 0.8, alpha: 1).setStroke()
            arc.stroke()
            let text = "\(Int(f * 100))%" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 70, weight: .black),
                .foregroundColor: NSColor.white,
                .strokeColor: NSColor.black, .strokeWidth: -3,
            ]
            let ts = text.size(withAttributes: attrs)
            text.draw(at: NSPoint(x: center.x - ts.width / 2, y: center.y - ts.height / 2), withAttributes: attrs)
            return true
        }
        NSApp.applicationIconImage = img
    }

    @MainActor static func clearProgress() {
        if let lastIcon { NSApp.applicationIconImage = lastIcon }
    }
}

// MARK: - X9: pixelização ao trocar de tela

struct PixelTransition: View {
    let theme: Theme
    let trigger: AnyHashable
    @State private var start: Date?

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                guard let s = start else { return }
                let p = tl.date.timeIntervalSince(s) / 0.38
                guard p < 1 else { return }
                let cell: CGFloat = 28
                let cols = Int(size.width / cell) + 1, rows = Int(size.height / cell) + 1
                // Sobe e desce: cobre até a metade, depois descobre
                let cover = p < 0.5 ? p * 2 : (1 - p) * 2
                for r in 0..<rows {
                    for c in 0..<cols {
                        let h = Double((c * 73 + r * 151) % 97) / 97
                        guard h < cover else { continue }
                        let col = (c + r) % 3 == 0 ? theme.secondary : ((c + r) % 3 == 1 ? theme.primary : theme.background)
                        ctx.fill(Path(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)), with: .color(col.opacity(0.85)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .onChange(of: trigger) { _ in start = Date() }
    }
}

// MARK: - X3: cartucho entrando no console

struct CartridgeIntro: View {
    let theme: Theme
    @State private var inserted = false
    @State private var powered = false

    var body: some View {
        VStack(spacing: 0) {
            // Cartucho
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(theme.secondary)
                    .frame(width: 130, height: 120)
                RoundedRectangle(cornerRadius: 3).fill(theme.background)
                    .frame(width: 100, height: 62).offset(y: -14)
                VStack(spacing: 2) {
                    Image(systemName: "bolt.fill").font(.system(size: 22, weight: .black)).foregroundColor(theme.primary)
                    Text("TURBO").font(.mono(11, .black)).foregroundColor(theme.primary)
                    Text("CLEAN").font(.mono(11, .black)).foregroundColor(theme.secondary)
                }
                .offset(y: -14)
                HStack(spacing: 4) {
                    ForEach(0..<8, id: \.self) { _ in Rectangle().fill(theme.background.opacity(0.6)).frame(width: 6, height: 10) }
                }
                .offset(y: 46)
            }
            .neonGlow(theme.secondary, radius: 8)
            .offset(y: inserted ? 70 : -160)
            .zIndex(0)
            // Console
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(theme.panel)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.primary, lineWidth: 2))
                    .frame(width: 280, height: 110)
                Rectangle().fill(theme.background).frame(width: 150, height: 10).offset(y: -45)
                HStack(spacing: 18) {
                    Circle().fill(powered ? Color.red : theme.dim.opacity(0.4)).frame(width: 12)
                        .shadow(color: powered ? .red : .clear, radius: 8)
                    Text("TURBO-SYSTEM").font(.mono(11, .black)).foregroundColor(theme.dim)
                    Capsule().fill(theme.dim.opacity(0.5)).frame(width: 36, height: 12)
                }
                .offset(y: 15)
            }
            .neonGlow(theme.primary, radius: 6)
            .zIndex(1)
        }
        .onAppear {
            SoundFX.shared.play(.whoosh)
            withAnimation(.easeIn(duration: 0.5)) { inserted = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                SoundFX.shared.play(.click)
                withAnimation { powered = true }
            }
        }
    }
}

// MARK: - X6: roupas e acessórios do robô

enum RobotOutfit: String, CaseIterable, Identifiable {
    case none, cap, shades, headphones, crown, helmet

    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Sem nada"
        case .cap: return "Boné"
        case .shades: return "Óculos escuros"
        case .headphones: return "Fones"
        case .crown: return "Coroa"
        case .helmet: return "Capacete espacial"
        }
    }
    var symbol: String {
        switch self {
        case .none: return "circle.slash"
        case .cap: return "graduationcap.fill"
        case .shades: return "sunglasses.fill"
        case .headphones: return "headphones"
        case .crown: return "crown.fill"
        case .helmet: return "globe"
        }
    }
    /// Nível necessário.
    var level: Int {
        switch self {
        case .none: return 1
        case .cap: return 2
        case .shades: return 3
        case .headphones: return 4
        case .helmet: return 5
        case .crown: return 7
        }
    }

    /// Desenha o acessório na grade 16x16 do robô.
    func draw(_ cell: (Int, Int, Color, Int, Int) -> Void, theme: Theme) {
        switch self {
        case .none: break
        case .cap:
            cell(3, 1, theme.secondary, 10, 2)
            cell(11, 2, theme.secondary, 4, 1)
        case .shades:
            cell(4, 4, .black, 3, 2); cell(9, 4, .black, 3, 2); cell(7, 4, .black, 2, 1)
            cell(4, 4, .white.opacity(0.5), 1, 1); cell(9, 4, .white.opacity(0.5), 1, 1)
        case .headphones:
            cell(3, 1, theme.accent, 10, 1)
            cell(1, 3, theme.accent, 2, 4); cell(13, 3, theme.accent, 2, 4)
        case .crown:
            cell(4, 0, .yellow, 8, 2)
            cell(4, -1, .yellow, 1, 1); cell(7, -1, .yellow, 2, 1); cell(11, -1, .yellow, 1, 1)
            cell(7, 0, .red, 2, 1)
        case .helmet:
            cell(1, 1, theme.primary.opacity(0.25), 14, 8)
            cell(2, 1, .white.opacity(0.5), 2, 1)
        }
    }
}
