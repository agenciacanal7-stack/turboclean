import Foundation
import AVFoundation

/// Pacotes de som sintetizados em tempo real (desbloqueáveis no Fliperama).
enum SoundPack: String, CaseIterable, Identifiable {
    case classic8bit, lofiMech, synthLaser

    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic8bit: return "8-bit Clássico"
        case .lofiMech: return "Teclado Lo-Fi"
        case .synthLaser: return "Laser Synthwave"
        }
    }

    var subtitle: String {
        switch self {
        case .classic8bit: return "Chiptune retrô de gabinete de fliperama"
        case .lofiMech: return "Cliques suaves de teclado mecânico e acordes quentes"
        case .synthLaser: return "Disparos laser e sintetizadores anos 80"
        }
    }

    var symbol: String {
        switch self {
        case .classic8bit: return "gamecontroller.fill"
        case .lofiMech: return "keyboard.fill"
        case .synthLaser: return "sparkles"
        }
    }

    var shopPrice: Int? {
        switch self {
        case .classic8bit: return nil
        case .lofiMech: return 150
        case .synthLaser: return 200
        }
    }
}

/// Efeitos sonoros gerados na hora (nenhum arquivo de áudio).
final class SoundFX {
    static let shared = SoundFX()

    enum Effect: CaseIterable {
        case click, hover, toggle, bootLine, boot, scanTick, found, zap, success, error, turbo, whoosh, undo
    }

    private enum Wave { case square, triangle, saw, noise, sine }

    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private var started = false
    private var lastPlayed: [Effect: TimeInterval] = [:]
    private let sampleRate: Double = 44_100

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "soundOn") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "soundOn") }
    }

    var volume: Float {
        get { UserDefaults.standard.object(forKey: "soundVolume") as? Float ?? 0.55 }
        set { UserDefaults.standard.set(newValue, forKey: "soundVolume") }
    }

    var pack: SoundPack {
        get { SoundPack(rawValue: UserDefaults.standard.string(forKey: "soundPack") ?? "") ?? .classic8bit }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "soundPack")
            rebuildBuffers(for: newValue)
        }
    }

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        for _ in 0..<8 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        rebuildBuffers(for: pack)
    }

    private func rebuildBuffers(for soundPack: SoundPack) {
        var next: [Effect: AVAudioPCMBuffer] = [:]
        for e in Effect.allCases { next[e] = render(e, pack: soundPack) }
        buffers = next
    }

    private func startIfNeeded() -> Bool {
        if started && engine.isRunning { return true }
        do {
            engine.prepare()
            try engine.start()
            started = true
            return true
        } catch {
            return false
        }
    }

    /// Toca um efeito. `minInterval` evita que sons repetidos virem um zumbido.
    func play(_ effect: Effect, minInterval: TimeInterval = 0) {
        guard enabled, volume > 0.001 else { return }
        let now = Date().timeIntervalSinceReferenceDate
        if minInterval > 0, let last = lastPlayed[effect], now - last < minInterval { return }
        lastPlayed[effect] = now
        guard let buffer = buffers[effect], startIfNeeded() else { return }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.volume = volume
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    // MARK: - Síntese

    private struct Note {
        let freq: Double
        let endFreq: Double
        let duration: Double
        let wave: Wave
        let gain: Double

        init(_ freq: Double, _ duration: Double, _ wave: Wave = .square, gain: Double = 0.5, to endFreq: Double? = nil) {
            self.freq = freq
            self.endFreq = endFreq ?? freq
            self.duration = duration
            self.wave = wave
            self.gain = gain
        }
    }

    private func notesFor(_ effect: Effect, pack: SoundPack) -> [Note] {
        switch pack {
        case .classic8bit:
            switch effect {
            case .click:
                return [Note(1400, 0.022, .square, gain: 0.25)]
            case .hover:
                return [Note(2300, 0.012, .triangle, gain: 0.12)]
            case .toggle:
                return [Note(880, 0.03, .square, gain: 0.25), Note(1320, 0.04, .square, gain: 0.25)]
            case .bootLine:
                return [Note(220, 0.025, .square, gain: 0.18), Note(0, 0.01), Note(330, 0.02, .square, gain: 0.14)]
            case .boot:
                return [
                    Note(523.25, 0.07), Note(659.25, 0.07), Note(783.99, 0.07), Note(1046.5, 0.07),
                    Note(0, 0.03), Note(1318.5, 0.08, .triangle, gain: 0.5), Note(1568, 0.28, .triangle, gain: 0.5),
                ]
            case .scanTick:
                return [Note(180, 0.018, .noise, gain: 0.12), Note(90, 0.02, .square, gain: 0.08)]
            case .found:
                return [Note(1046.5, 0.035, .triangle, gain: 0.3), Note(1568, 0.05, .triangle, gain: 0.3)]
            case .zap:
                return [Note(1900, 0.16, .square, gain: 0.22, to: 160)]
            case .success:
                return [
                    Note(392, 0.09), Note(523.25, 0.09), Note(659.25, 0.09), Note(783.99, 0.12),
                    Note(0, 0.05), Note(659.25, 0.09), Note(783.99, 0.09),
                    Note(1046.5, 0.45, .triangle, gain: 0.55),
                ]
            case .error:
                return [Note(160, 0.12, .square, gain: 0.3), Note(0, 0.04), Note(120, 0.2, .square, gain: 0.3)]
            case .turbo:
                return [Note(110, 0.55, .saw, gain: 0.3, to: 1400), Note(1400, 0.12, .noise, gain: 0.2, to: 300)]
            case .whoosh:
                return [Note(300, 0.25, .noise, gain: 0.18, to: 1200)]
            case .undo:
                return [Note(1046.5, 0.05, .triangle, gain: 0.3), Note(783.99, 0.05, .triangle, gain: 0.3), Note(523.25, 0.09, .triangle, gain: 0.3)]
            }

        case .lofiMech:
            switch effect {
            case .click:
                return [Note(260, 0.016, .noise, gain: 0.22, to: 110), Note(180, 0.018, .sine, gain: 0.26, to: 90)]
            case .hover:
                return [Note(420, 0.01, .sine, gain: 0.08)]
            case .toggle:
                return [Note(320, 0.025, .sine, gain: 0.24, to: 440), Note(520, 0.03, .triangle, gain: 0.2)]
            case .bootLine:
                return [Note(293.66, 0.03, .sine, gain: 0.18), Note(349.23, 0.03, .sine, gain: 0.15)]
            case .boot:
                return [
                    Note(261.63, 0.09, .sine, gain: 0.38), Note(329.63, 0.09, .sine, gain: 0.38),
                    Note(392.0, 0.09, .sine, gain: 0.38), Note(493.88, 0.11, .triangle, gain: 0.4),
                    Note(523.25, 0.32, .sine, gain: 0.42),
                ]
            case .scanTick:
                return [Note(210, 0.014, .noise, gain: 0.1, to: 90)]
            case .found:
                return [Note(587.33, 0.05, .sine, gain: 0.3), Note(880, 0.08, .sine, gain: 0.28)]
            case .zap:
                return [Note(680, 0.11, .triangle, gain: 0.28, to: 180)]
            case .success:
                return [
                    Note(349.23, 0.09, .sine, gain: 0.4), Note(440.0, 0.09, .sine, gain: 0.4),
                    Note(523.25, 0.1, .sine, gain: 0.4), Note(659.25, 0.36, .sine, gain: 0.45),
                ]
            case .error:
                return [Note(220, 0.11, .sine, gain: 0.3, to: 185), Note(165, 0.18, .sine, gain: 0.3)]
            case .turbo:
                return [Note(160, 0.38, .triangle, gain: 0.34, to: 640), Note(640, 0.14, .sine, gain: 0.3, to: 880)]
            case .whoosh:
                return [Note(240, 0.22, .noise, gain: 0.14, to: 720)]
            case .undo:
                return [Note(523.25, 0.06, .sine, gain: 0.28), Note(392, 0.08, .sine, gain: 0.26)]
            }

        case .synthLaser:
            switch effect {
            case .click:
                return [Note(1800, 0.025, .saw, gain: 0.18, to: 650)]
            case .hover:
                return [Note(2600, 0.012, .sine, gain: 0.1, to: 1900)]
            case .toggle:
                return [Note(660, 0.035, .saw, gain: 0.2, to: 1320), Note(1320, 0.04, .triangle, gain: 0.22)]
            case .bootLine:
                return [Note(440, 0.028, .saw, gain: 0.16, to: 880)]
            case .boot:
                return [
                    Note(440, 0.06, .saw, gain: 0.3), Note(554.37, 0.06, .saw, gain: 0.3),
                    Note(659.25, 0.06, .saw, gain: 0.3), Note(880, 0.08, .saw, gain: 0.35),
                    Note(1108.73, 0.1, .triangle, gain: 0.4), Note(1318.5, 0.3, .triangle, gain: 0.42),
                ]
            case .scanTick:
                return [Note(1100, 0.016, .saw, gain: 0.1, to: 420)]
            case .found:
                return [Note(880, 0.04, .saw, gain: 0.25, to: 1760), Note(1760, 0.06, .sine, gain: 0.28)]
            case .zap:
                return [Note(2600, 0.14, .saw, gain: 0.25, to: 190)]
            case .success:
                return [
                    Note(440, 0.07, .saw, gain: 0.32), Note(554.37, 0.07, .saw, gain: 0.32),
                    Note(659.25, 0.07, .saw, gain: 0.34), Note(880, 0.1, .saw, gain: 0.36),
                    Note(1318.5, 0.42, .triangle, gain: 0.45),
                ]
            case .error:
                return [Note(320, 0.14, .saw, gain: 0.26, to: 110), Note(140, 0.2, .saw, gain: 0.26, to: 80)]
            case .turbo:
                return [Note(180, 0.45, .saw, gain: 0.34, to: 2200), Note(2200, 0.14, .triangle, gain: 0.28, to: 880)]
            case .whoosh:
                return [Note(420, 0.24, .noise, gain: 0.18, to: 2200)]
            case .undo:
                return [Note(1318.5, 0.05, .saw, gain: 0.22, to: 880), Note(880, 0.08, .triangle, gain: 0.26, to: 440)]
            }
        }
    }

    private func render(_ effect: Effect, pack: SoundPack) -> AVAudioPCMBuffer {
        let notes = notesFor(effect, pack: pack)

        var samples: [Float] = []
        var phase = 0.0
        var noiseValue: Double = 0
        var noiseCounter = 0
        for note in notes {
            let count = Int(note.duration * sampleRate)
            let attack = min(Int(0.004 * sampleRate), count / 4)
            let release = min(Int(0.03 * sampleRate), count / 2)
            for i in 0..<count {
                let t = Double(i) / Double(max(1, count - 1))
                let freq = note.freq + (note.endFreq - note.freq) * t
                var value: Double = 0
                if note.freq > 0 {
                    phase += freq / sampleRate
                    if phase >= 1 { phase -= floor(phase) }
                    switch note.wave {
                    case .square:
                        value = phase < 0.5 ? 1 : -1
                    case .triangle:
                        value = phase < 0.5 ? (phase * 4 - 1) : (3 - phase * 4)
                    case .saw:
                        value = phase * 2 - 1
                    case .sine:
                        value = sin(phase * 2 * Double.pi)
                    case .noise:
                        let hold = max(1, Int(sampleRate / max(50, freq * 8)))
                        noiseCounter += 1
                        if noiseCounter >= hold {
                            noiseCounter = 0
                            noiseValue = Double.random(in: -1...1)
                        }
                        value = noiseValue
                    }
                }
                var env = 1.0
                if i < attack { env = Double(i) / Double(max(1, attack)) }
                if i > count - release { env = Double(count - i) / Double(max(1, release)) }
                samples.append(Float(value * env * note.gain * 0.6))
            }
        }

        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(1, samples.count)))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        if let channel = buffer.floatChannelData?[0] {
            for (i, v) in samples.enumerated() { channel[i] = v }
        }
        return buffer
    }
}
