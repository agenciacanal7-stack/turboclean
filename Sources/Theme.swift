import SwiftUI

// MARK: - Temas

enum ThemeKind: String, CaseIterable, Identifiable {
    case vintage, neon, terminal, amber, matrix, tron, crt, gameboy, cyberpunk, neogeo, vaporwave

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vintage: return "Console Vintage"
        case .neon: return "Neon Synthwave"
        case .terminal: return "Terminal Verde"
        case .amber: return "Monitor Âmbar"
        case .matrix: return "Matrix"
        case .tron: return "Tron"
        case .crt: return "TV de Tubo"
        case .gameboy: return "GameBoy Clássico"
        case .cyberpunk: return "Cyberpunk 2077"
        case .neogeo: return "Neo-Geo Arcade"
        case .vaporwave: return "Vaporwave Sunset"
        }
    }

    /// Conquista que libera a skin (nil = gratuita ou vendida na Loja).
    var unlockedBy: Achievement? {
        switch self {
        case .matrix: return .firstMission
        case .tron: return .firstGB
        case .crt: return .organizer
        default: return nil
        }
    }

    /// Preço em TurboCoins na Loja do Fliperama (nil = não é item da loja).
    var shopPrice: Int? {
        switch self {
        case .gameboy: return 120
        case .neogeo: return 160
        case .cyberpunk: return 200
        case .vaporwave: return 240
        default: return nil
        }
    }

    var lockHint: String {
        if let a = unlockedBy { return a.hint }
        if let p = shopPrice { return "\(p) fichas na Loja" }
        return ""
    }
}

struct Theme {
    let primary: Color
    let secondary: Color
    let accent: Color
    let background: Color
    let panel: Color
    let text: Color
    let dim: Color
    let danger: Color

    static func make(_ kind: ThemeKind) -> Theme {
        switch kind {
        case .vintage:
            // Painel de rádio/fliperama dos anos 70-80: âmbar quente, verde-água de fósforo e creme.
            return Theme(
                primary: Color(red: 1.0, green: 0.66, blue: 0.2),
                secondary: Color(red: 0.24, green: 0.86, blue: 0.76),
                accent: Color(red: 0.98, green: 0.84, blue: 0.5),
                background: Color(red: 0.075, green: 0.055, blue: 0.045),
                panel: Color(red: 0.15, green: 0.11, blue: 0.085),
                text: Color(red: 0.99, green: 0.94, blue: 0.84),
                dim: Color(red: 0.66, green: 0.56, blue: 0.44),
                danger: Color(red: 0.96, green: 0.34, blue: 0.25)
            )
        case .neon:
            return Theme(
                primary: Color(red: 0.0, green: 0.95, blue: 1.0),
                secondary: Color(red: 1.0, green: 0.22, blue: 0.78),
                accent: Color(red: 0.62, green: 0.35, blue: 1.0),
                background: Color(red: 0.035, green: 0.02, blue: 0.08),
                panel: Color(red: 0.08, green: 0.05, blue: 0.15),
                text: Color(red: 0.92, green: 0.95, blue: 1.0),
                dim: Color(red: 0.55, green: 0.55, blue: 0.72),
                danger: Color(red: 1.0, green: 0.55, blue: 0.1)
            )
        case .terminal:
            return Theme(
                primary: Color(red: 0.2, green: 1.0, blue: 0.4),
                secondary: Color(red: 0.1, green: 0.75, blue: 0.3),
                accent: Color(red: 0.65, green: 1.0, blue: 0.65),
                background: Color(red: 0.0, green: 0.02, blue: 0.0),
                panel: Color(red: 0.02, green: 0.08, blue: 0.03),
                text: Color(red: 0.75, green: 1.0, blue: 0.78),
                dim: Color(red: 0.3, green: 0.6, blue: 0.35),
                danger: Color(red: 1.0, green: 0.85, blue: 0.2)
            )
        case .matrix:
            return Theme(
                primary: Color(red: 0.0, green: 1.0, blue: 0.35),
                secondary: Color(red: 0.55, green: 1.0, blue: 0.6),
                accent: Color(red: 0.0, green: 0.7, blue: 0.25),
                background: Color(red: 0.0, green: 0.03, blue: 0.01),
                panel: Color(red: 0.0, green: 0.07, blue: 0.03),
                text: Color(red: 0.8, green: 1.0, blue: 0.82),
                dim: Color(red: 0.2, green: 0.55, blue: 0.3),
                danger: Color(red: 1.0, green: 0.3, blue: 0.3)
            )
        case .tron:
            return Theme(
                primary: Color(red: 0.35, green: 0.9, blue: 1.0),
                secondary: Color(red: 1.0, green: 0.55, blue: 0.1),
                accent: Color(red: 0.6, green: 0.95, blue: 1.0),
                background: Color(red: 0.0, green: 0.02, blue: 0.05),
                panel: Color(red: 0.02, green: 0.06, blue: 0.11),
                text: Color(red: 0.85, green: 0.97, blue: 1.0),
                dim: Color(red: 0.35, green: 0.55, blue: 0.65),
                danger: Color(red: 1.0, green: 0.35, blue: 0.15)
            )
        case .crt:
            return Theme(
                primary: Color(red: 0.55, green: 1.0, blue: 0.85),
                secondary: Color(red: 1.0, green: 0.4, blue: 0.55),
                accent: Color(red: 0.95, green: 0.95, blue: 0.6),
                background: Color(red: 0.04, green: 0.05, blue: 0.06),
                panel: Color(red: 0.08, green: 0.1, blue: 0.11),
                text: Color(red: 0.88, green: 0.96, blue: 0.92),
                dim: Color(red: 0.45, green: 0.55, blue: 0.52),
                danger: Color(red: 1.0, green: 0.6, blue: 0.2)
            )
        case .amber:
            return Theme(
                primary: Color(red: 1.0, green: 0.72, blue: 0.1),
                secondary: Color(red: 1.0, green: 0.45, blue: 0.05),
                accent: Color(red: 1.0, green: 0.86, blue: 0.45),
                background: Color(red: 0.05, green: 0.025, blue: 0.0),
                panel: Color(red: 0.11, green: 0.06, blue: 0.01),
                text: Color(red: 1.0, green: 0.9, blue: 0.7),
                dim: Color(red: 0.65, green: 0.48, blue: 0.25),
                danger: Color(red: 1.0, green: 0.3, blue: 0.2)
            )
        case .gameboy:
            // Verde oliva clássico de tela LCD portátil, contraste confortável no escuro.
            return Theme(
                primary: Color(red: 0.61, green: 0.74, blue: 0.06),
                secondary: Color(red: 0.55, green: 0.67, blue: 0.06),
                accent: Color(red: 0.78, green: 0.88, blue: 0.36),
                background: Color(red: 0.05, green: 0.11, blue: 0.05),
                panel: Color(red: 0.09, green: 0.18, blue: 0.08),
                text: Color(red: 0.86, green: 0.93, blue: 0.68),
                dim: Color(red: 0.42, green: 0.56, blue: 0.32),
                danger: Color(red: 0.92, green: 0.52, blue: 0.22)
            )
        case .cyberpunk:
            // Amarelo elétrico + ciano + carvão noturno.
            return Theme(
                primary: Color(red: 0.99, green: 0.93, blue: 0.04),
                secondary: Color(red: 0.0, green: 0.94, blue: 1.0),
                accent: Color(red: 1.0, green: 0.16, blue: 0.44),
                background: Color(red: 0.05, green: 0.04, blue: 0.07),
                panel: Color(red: 0.1, green: 0.08, blue: 0.14),
                text: Color(red: 0.96, green: 0.96, blue: 0.98),
                dim: Color(red: 0.58, green: 0.54, blue: 0.68),
                danger: Color(red: 1.0, green: 0.18, blue: 0.34)
            )
        case .neogeo:
            // Gabinete MVS vermelho + dourado + preto piano.
            return Theme(
                primary: Color(red: 1.0, green: 0.24, blue: 0.22),
                secondary: Color(red: 1.0, green: 0.78, blue: 0.16),
                accent: Color(red: 0.25, green: 0.78, blue: 1.0),
                background: Color(red: 0.05, green: 0.04, blue: 0.05),
                panel: Color(red: 0.12, green: 0.08, blue: 0.09),
                text: Color(red: 0.98, green: 0.95, blue: 0.92),
                dim: Color(red: 0.62, green: 0.52, blue: 0.52),
                danger: Color(red: 1.0, green: 0.35, blue: 0.2)
            )
        case .vaporwave:
            // Pôr do sol pastel: pêssego, magenta e turquesa.
            return Theme(
                primary: Color(red: 1.0, green: 0.46, blue: 0.72),
                secondary: Color(red: 0.34, green: 0.92, blue: 0.88),
                accent: Color(red: 1.0, green: 0.74, blue: 0.42),
                background: Color(red: 0.07, green: 0.04, blue: 0.12),
                panel: Color(red: 0.13, green: 0.08, blue: 0.21),
                text: Color(red: 0.98, green: 0.92, blue: 0.99),
                dim: Color(red: 0.64, green: 0.54, blue: 0.76),
                danger: Color(red: 1.0, green: 0.38, blue: 0.38)
            )
        }
    }
}

// MARK: - Tipografia

extension Font {
    /// Tipografia principal do TurboClean 5.1: geométrica arredondada, limpa e fácil de ler (pensada para TDAH).
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Números e placares com dígitos alinhados (sem pulo de largura).
    static func arcade(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    /// Fonte de código usada apenas no log técnico.
    static func code(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Painel com brilho

struct NeonPanel: ViewModifier {
    let theme: Theme
    var color: Color? = nil
    var glow: Bool = true

    func body(content: Content) -> some View {
        let c = color ?? theme.primary
        return content
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [theme.panel.opacity(0.98), theme.background.opacity(0.94)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.13), Color.black.opacity(0.42)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .inset(by: 3)
                    .stroke(c.opacity(glow ? 0.72 : 0.28), lineWidth: glow ? 1.5 : 1)
            )
            .shadow(color: glow ? c.opacity(0.32) : Color.black.opacity(0.38), radius: glow ? 12 : 6, y: glow ? 0 : 3)
    }
}

extension View {
    func neonPanel(_ theme: Theme, color: Color? = nil, glow: Bool = true) -> some View {
        modifier(NeonPanel(theme: theme, color: color, glow: glow))
    }

    func neonGlow(_ color: Color, radius: CGFloat = 6) -> some View {
        shadow(color: color.opacity(0.75), radius: radius)
    }
}

// MARK: - Botões

struct NeonButtonStyle: ButtonStyle {
    let color: Color
    var prominent: Bool = false
    var big: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: big ? 16 : 13, weight: .bold, design: .rounded))
            .padding(.horizontal, big ? 24 : 14)
            .padding(.vertical, big ? 13 : 8)
            .foregroundColor(prominent ? Color.black : color)
            .background(
                RoundedRectangle(cornerRadius: big ? 13 : 10, style: .continuous)
                    .fill(
                        prominent
                        ? LinearGradient(colors: [color, color.opacity(0.84)], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [color.opacity(configuration.isPressed ? 0.28 : 0.12), color.opacity(configuration.isPressed ? 0.18 : 0.05)], startPoint: .top, endPoint: .bottom)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: big ? 13 : 10, style: .continuous)
                    .stroke(color.opacity(prominent ? 0.9 : 0.6), lineWidth: prominent ? 1.5 : 1.2)
            )
            .shadow(color: color.opacity(isEnabled ? (prominent ? 0.6 : 0.25) : 0), radius: prominent ? 12 : 5, y: 2)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.35)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed { SoundFX.shared.play(.click) }
            }
    }
}

// MARK: - Texto com glitch (separação RGB tremida)

struct GlitchText: View {
    let text: String
    let font: Font
    let color: Color
    let theme: Theme
    var intensity: CGFloat = 1

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.07)) { context in
            let seed = context.date.timeIntervalSinceReferenceDate
            let burst = sin(seed * 3.1) > 0.55
            let dx: CGFloat = burst ? CGFloat.random(in: -4...4) * intensity : CGFloat.random(in: -1...1) * intensity
            let dy: CGFloat = burst ? CGFloat.random(in: -2...2) * intensity : 0
            ZStack {
                Text(text).font(font).foregroundColor(theme.secondary.opacity(0.85)).offset(x: -dx, y: dy)
                Text(text).font(font).foregroundColor(theme.primary.opacity(0.85)).offset(x: dx, y: -dy)
                Text(text).font(font).foregroundColor(color)
                    .offset(x: burst ? CGFloat.random(in: -2...2) : 0)
            }
            .neonGlow(theme.primary, radius: 6)
        }
    }
}

// MARK: - Barra de progresso neon

struct NeonProgressBar: View {
    let theme: Theme
    let value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(theme.dim.opacity(0.2))
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [theme.primary, theme.secondary], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, value)))))
                    .neonGlow(theme.secondary, radius: 6)
                // Segmentos estilo anos 80
                HStack(spacing: 4) {
                    ForEach(0..<40, id: \.self) { _ in
                        Rectangle().fill(Color.black.opacity(0.35)).frame(width: 2)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(height: 14)
        .animation(.easeOut(duration: 0.25), value: value)
    }
}

// MARK: - Passos 1-2-3

struct StepsIndicator: View {
    let theme: Theme
    /// 0 = analisar, 1 = revisar, 2 = limpar, 3 = concluído
    let current: Int

    private let steps = [("1", "ANALISAR", "magnifyingglass"), ("2", "REVISAR", "checklist"), ("3", "LIMPAR", "bolt.fill")]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<steps.count, id: \.self) { i in
                let done = i < current
                let active = i == current
                HStack(spacing: 6) {
                    ZStack {
                        Circle()
                            .fill(done || active ? theme.primary : theme.panel)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().stroke(theme.primary.opacity(0.7), lineWidth: 1))
                        Image(systemName: done ? "checkmark" : steps[i].2)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(done || active ? theme.background : theme.dim)
                    }
                    .shadow(color: active ? theme.primary : .clear, radius: 6)
                    Text(steps[i].1)
                        .font(.mono(10, active ? .black : .bold))
                        .foregroundColor(active ? theme.primary : (done ? theme.text : theme.dim))
                }
                if i < steps.count - 1 {
                    Rectangle()
                        .fill(done ? theme.primary : theme.dim.opacity(0.4))
                        .frame(width: 26, height: 2)
                }
            }
        }
    }
}

// MARK: - Linhas de varredura (monitor antigo)

struct ScanlinesOverlay: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.22)))
                y += 3
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Grade synthwave com sol neon

struct SynthwaveBackground: View {
    let theme: Theme

    var body: some View {
        Canvas { context, size in
            let horizon = size.height * 0.52
            // Sol
            let sunRadius = min(size.width, size.height) * 0.22
            let sunCenter = CGPoint(x: size.width * 0.78, y: horizon)
            let sunRect = CGRect(x: sunCenter.x - sunRadius, y: sunCenter.y - sunRadius, width: sunRadius * 2, height: sunRadius * 2)
            var sunContext = context
            sunContext.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)))
            sunContext.fill(
                Path(ellipseIn: sunRect),
                with: .linearGradient(
                    Gradient(colors: [theme.accent.opacity(0.55), theme.secondary.opacity(0.35)]),
                    startPoint: CGPoint(x: sunCenter.x, y: sunRect.minY),
                    endPoint: CGPoint(x: sunCenter.x, y: horizon)
                )
            )
            // Faixas do sol
            var stripeY = sunCenter.y - sunRadius * 0.35
            var stripeH: CGFloat = 2
            while stripeY < horizon {
                sunContext.fill(Path(CGRect(x: sunRect.minX, y: stripeY, width: sunRect.width, height: stripeH)), with: .color(theme.background))
                stripeY += 9
                stripeH += 1
            }
            // Grade em perspectiva
            let lineColor = GraphicsContext.Shading.color(theme.secondary.opacity(0.28))
            var hy: CGFloat = 0
            var step: CGFloat = 4
            while horizon + hy < size.height {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: horizon + hy))
                p.addLine(to: CGPoint(x: size.width, y: horizon + hy))
                context.stroke(p, with: lineColor, lineWidth: 1)
                hy += step
                step *= 1.28
            }
            let vanishing = CGPoint(x: size.width / 2, y: horizon)
            for i in -14...14 {
                var p = Path()
                p.move(to: vanishing)
                p.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i) * size.width / 9, y: size.height))
                context.stroke(p, with: lineColor, lineWidth: 1)
            }
            var hp = Path()
            hp.move(to: CGPoint(x: 0, y: horizon))
            hp.addLine(to: CGPoint(x: size.width, y: horizon))
            context.stroke(hp, with: .color(theme.primary.opacity(0.6)), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Turbina girando

struct TurbineView: View {
    let theme: Theme
    /// 0 = parado, 1 = velocidade máxima
    var speed: Double
    var size: CGFloat = 80

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let rate = 25 + 520 * speed
            let spin = (t * rate).truncatingRemainder(dividingBy: 360)
            let pulse = 0.85 + 0.15 * sin(t * (2 + 10 * speed))
            ZStack {
                // Anel externo segmentado
                Circle()
                    .stroke(theme.primary, style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round, dash: [size * 0.16, size * 0.07]))
                    .rotationEffect(.degrees(spin))
                // Anel do meio, girando ao contrário
                Circle()
                    .stroke(theme.secondary, style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round, dash: [size * 0.04, size * 0.06]))
                    .padding(size * 0.12)
                    .rotationEffect(.degrees(-spin * 1.6))
                // Núcleo
                Circle()
                    .fill(RadialGradient(colors: [theme.primary.opacity(0.35 * pulse), .clear], center: .center, startRadius: 0, endRadius: size * 0.32))
                    .padding(size * 0.2)
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.36, weight: .black))
                    .foregroundColor(theme.primary)
                    .scaleEffect(pulse)
                    .shadow(color: theme.primary, radius: 6 * pulse)
            }
            .frame(width: size, height: size)
            .neonGlow(theme.primary, radius: 8)
        }
    }
}

// MARK: - Velocímetro (nota de saúde)

struct SpeedometerGauge: View {
    let theme: Theme
    /// 0...100
    let value: Double
    let label: String

    private let startAngle: Double = 150
    private let sweep: Double = 240

    var body: some View {
        GeometryReader { geo in
            gauge(in: geo.size)
        }
    }

    private func point(_ center: CGPoint, _ radius: CGFloat, _ degrees: Double) -> CGPoint {
        let r = degrees * Double.pi / 180
        return CGPoint(x: center.x + CGFloat(cos(r)) * radius, y: center.y + CGFloat(sin(r)) * radius)
    }

    private func arc(_ center: CGPoint, _ radius: CGFloat, to fraction: Double) -> Path {
        var p = Path()
        let end: Double = startAngle + sweep * fraction
        p.addArc(center: center, radius: radius, startAngle: .degrees(startAngle), endAngle: .degrees(end), clockwise: false)
        return p
    }

    private func ticks(_ center: CGPoint, _ radius: CGFloat, major: Bool) -> Path {
        var p = Path()
        for i in 0...10 where (i % 5 == 0) == major {
            let deg: Double = startAngle + sweep * Double(i) / 10
            p.move(to: point(center, radius - 18, deg))
            p.addLine(to: point(center, radius - 28, deg))
        }
        return p
    }

    private func needle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        var p = Path()
        p.move(to: center)
        p.addLine(to: point(center, radius - 22, startAngle + sweep * value / 100))
        return p
    }

    private func gauge(in size: CGSize) -> some View {
        let side: CGFloat = min(size.width, size.height * 1.25)
        let radius: CGFloat = side / 2 - 12
        let center = CGPoint(x: size.width / 2, y: radius + 14)
        let fraction: Double = max(0.001, value / 100)
        let gradient = AngularGradient(
            colors: [theme.danger, theme.secondary, theme.primary],
            center: .center,
            startAngle: .degrees(startAngle),
            endAngle: .degrees(startAngle + sweep)
        )
        let thick = StrokeStyle(lineWidth: 10, lineCap: .round)
        return ZStack {
            arc(center, radius, to: 1)
                .stroke(theme.dim.opacity(0.3), style: thick)
            arc(center, radius, to: fraction)
                .stroke(gradient, style: thick)
                .neonGlow(theme.primary, radius: 8)
            ticks(center, radius, major: true)
                .stroke(theme.text.opacity(0.6), lineWidth: 3)
            ticks(center, radius, major: false)
                .stroke(theme.text.opacity(0.6), lineWidth: 1.5)
            needle(center, radius)
                .stroke(theme.secondary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .neonGlow(theme.secondary)
            Circle()
                .fill(theme.secondary)
                .frame(width: 14, height: 14)
                .position(center)
            VStack(spacing: 2) {
                Text("\(Int(value.rounded()))")
                    .font(.mono(40, .black))
                    .foregroundColor(theme.text)
                    .neonGlow(theme.primary)
                Text(label)
                    .font(.mono(11, .bold))
                    .foregroundColor(theme.dim)
            }
            .position(x: center.x, y: center.y + radius * 0.55)
        }
    }
}

// MARK: - Anel do disco

struct RingSegment: Identifiable {
    let id = UUID()
    let label: String
    let value: Double
    let color: Color
}

struct RingChart: View {
    let segments: [RingSegment]
    var lineWidth: CGFloat = 22

    var body: some View {
        let total = max(1, segments.reduce(0) { $0 + $1.value })
        ZStack {
            ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                let start = segments.prefix(index).reduce(0) { $0 + $1.value } / total
                let end = start + segment.value / total
                Circle()
                    .trim(from: CGFloat(start), to: CGFloat(max(start, end - 0.004)))
                    .stroke(segment.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: segment.color.opacity(0.7), radius: 6)
            }
        }
        .padding(lineWidth / 2)
    }
}

// MARK: - Confete

struct ConfettiView: View {
    let colors: [Color]
    @State private var start = Date()

    private struct Particle {
        let x: Double
        let speed: Double
        let drift: Double
        let size: Double
        let spin: Double
        let colorIndex: Int
        let delay: Double
    }

    @State private var particles: [Particle] = (0..<160).map { _ in
        Particle(
            x: Double.random(in: 0...1),
            speed: Double.random(in: 120...320),
            drift: Double.random(in: -60...60),
            size: Double.random(in: 5...11),
            spin: Double.random(in: 1...6),
            colorIndex: Int.random(in: 0...10),
            delay: Double.random(in: 0...1.2)
        )
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                for p in particles {
                    let lt = t - p.delay
                    guard lt > 0 else { continue }
                    let y = -20 + lt * p.speed
                    guard y < size.height + 20 else { continue }
                    let x = p.x * size.width + sin(lt * p.spin) * p.drift
                    let rect = CGRect(x: x, y: y, width: p.size, height: p.size * 0.5)
                    var ctx = context
                    ctx.translateBy(x: rect.midX, y: rect.midY)
                    ctx.rotate(by: .radians(lt * p.spin))
                    ctx.translateBy(x: -rect.midX, y: -rect.midY)
                    ctx.fill(Path(rect), with: .color(colors[p.colorIndex % max(1, colors.count)]))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Etiqueta

struct Pill: View {
    let text: String
    let color: Color

    init(_ text: String, color: Color) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.mono(9, .bold))
            .textCase(.uppercase)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.15)))
            .overlay(Capsule().stroke(color.opacity(0.7), lineWidth: 1))
            .foregroundColor(color)
    }
}

// MARK: - Caixa de seleção

enum CheckState {
    case on, off, mixed
}

struct NeonCheckBox: View {
    let theme: Theme
    let state: CheckState
    let action: () -> Void

    var body: some View {
        Button {
            SoundFX.shared.play(.toggle)
            action()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(state == .off ? theme.background.opacity(0.65) : theme.primary)
                    .frame(width: 19, height: 19)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(state == .off ? theme.dim.opacity(0.75) : theme.primary, lineWidth: 1.5)
                    .frame(width: 19, height: 19)
                if state == .on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(.black)
                } else if state == .mixed {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(.black)
                }
            }
            .shadow(color: state == .off ? .clear : theme.primary.opacity(0.45), radius: 5)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Formatação

func formatBytes(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 MB" }
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
    return formatter.string(fromByteCount: bytes)
}

func formatDate(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "pt_BR")
    f.dateStyle = .medium
    f.timeStyle = .short
    return f.string(from: date)
}

// MARK: - Cabeçalho de tela

struct ScreenHeader: View {
    let theme: Theme
    let title: String
    let subtitle: String
    let symbol: String
    var helpText: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.primary.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(theme.primary.opacity(0.45), lineWidth: 1.2))
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(theme.primary)
                    .neonGlow(theme.primary, radius: 5)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .foregroundColor(theme.text)
                    if let helpText {
                        HelpButton(theme: theme, text: helpText, compact: true)
                    }
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundColor(theme.dim)
                }
            }
            Spacer()
        }
    }
}


// MARK: - Fundos vivos

/// Estrelas piscando + grade synthwave andando devagar.
struct LiveBackground: View {
    let theme: Theme
    let kind: ThemeKind

    private struct Star { let x: Double; let y: Double; let s: Double; let phase: Double }
    @State private var stars: [Star] = (0..<90).map { _ in
        Star(x: .random(in: 0...1), y: .random(in: 0...0.55), s: .random(in: 0.6...2.2), phase: .random(in: 0...6.28))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                if kind == .matrix {
                    drawMatrix(context: context, size: size, t: t)
                    return
                }
                for star in stars {
                    let a = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 1.5 + star.phase))
                    let r = CGRect(x: star.x * size.width, y: star.y * size.height, width: star.s, height: star.s)
                    context.fill(Path(ellipseIn: r), with: .color(theme.text.opacity(a * 0.7)))
                }
                let horizon = size.height * 0.62
                let lineColor = GraphicsContext.Shading.color(theme.secondary.opacity(kind == .tron ? 0.35 : 0.22))
                // Linhas horizontais "andando" em direção ao usuário
                let offset = (t * 0.35).truncatingRemainder(dividingBy: 1)
                for i in 0..<14 {
                    let k = (Double(i) + offset) / 14
                    let y = horizon + (size.height - horizon) * CGFloat(k * k)
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(p, with: lineColor, lineWidth: 1)
                }
                let vanishing = CGPoint(x: size.width / 2, y: horizon)
                for i in -16...16 {
                    var p = Path()
                    p.move(to: vanishing)
                    p.addLine(to: CGPoint(x: size.width / 2 + CGFloat(i) * size.width / 10, y: size.height))
                    context.stroke(p, with: lineColor, lineWidth: 1)
                }
                var hp = Path()
                hp.move(to: CGPoint(x: 0, y: horizon))
                hp.addLine(to: CGPoint(x: size.width, y: horizon))
                context.stroke(hp, with: .color(theme.primary.opacity(0.35)), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
    }

    private func drawMatrix(context: GraphicsContext, size: CGSize, t: Double) {
        let glyphs = Array("ｱｲｳｴｵｶｷｸｹｺ0123456789TURBOCLEAN")
        let col: CGFloat = 16
        let columns = Int(size.width / col)
        for c in 0..<columns {
            let speed = 40 + Double((c * 37) % 60)
            let head = (t * speed + Double(c * 97)).truncatingRemainder(dividingBy: Double(size.height + 300)) - 150
            for k in 0..<14 {
                let y = head - Double(k) * 16
                guard y > -16 && y < Double(size.height) else { continue }
                let g = glyphs[(c * 7 + k + Int(t * 6)) % glyphs.count]
                let alpha = k == 0 ? 0.9 : max(0, 0.55 - Double(k) * 0.04)
                context.draw(Text(String(g)).font(.mono(12)).foregroundColor(theme.primary.opacity(alpha)),
                             at: CGPoint(x: CGFloat(c) * col + 8, y: CGFloat(y)))
            }
        }
    }
}

/// Efeito de TV de tubo: bordas escurecidas e linhas mais fortes.
struct CRTOverlay: View {
    var body: some View {
        ZStack {
            RadialGradient(colors: [.clear, .black.opacity(0.65)], center: .center, startRadius: 280, endRadius: 900)
            Canvas { context, size in
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1.4)), with: .color(.black.opacity(0.35)))
                    y += 3
                }
            }
            TimelineView(.periodic(from: .now, by: 0.12)) { tl in
                Color.white.opacity(0.012 + 0.01 * sin(tl.date.timeIntervalSinceReferenceDate * 40))
            }
        }
        .allowsHitTesting(false)
    }
}
