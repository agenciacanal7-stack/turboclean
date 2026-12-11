import Foundation
import AVFoundation

/// Efeitos sonoros 8-bit gerados na hora (nenhum arquivo de áudio).
final class SoundFX {
    static let shared = SoundFX()

    enum Effect: CaseIterable {
        case click, hover, toggle, bootLine, boot, scanTick, found, zap, success, error, turbo, whoosh, undo
    }

    private enum Wave { case square, triangle, saw, noise }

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

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        for _ in 0..<8 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        for e in Effect.allCases { buffers[e] = render(e) }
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

    private func render(_ effect: Effect) -> AVAudioPCMBuffer {
        let notes: [Note]
        switch effect {
        case .click:
            notes = [Note(1400, 0.022, .square, gain: 0.25)]
        case .hover:
            notes = [Note(2300, 0.012, .triangle, gain: 0.12)]
        case .toggle:
            notes = [Note(880, 0.03, .square, gain: 0.25), Note(1320, 0.04, .square, gain: 0.25)]
        case .bootLine:
            notes = [Note(220, 0.025, .square, gain: 0.18), Note(0, 0.01), Note(330, 0.02, .square, gain: 0.14)]
        case .boot:
            notes = [
                Note(523.25, 0.07), Note(659.25, 0.07), Note(783.99, 0.07), Note(1046.5, 0.07),
                Note(0, 0.03), Note(1318.5, 0.08, .triangle, gain: 0.5), Note(1568, 0.28, .triangle, gain: 0.5),
            ]
        case .scanTick:
            notes = [Note(180, 0.018, .noise, gain: 0.12), Note(90, 0.02, .square, gain: 0.08)]
        case .found:
            notes = [Note(1046.5, 0.035, .triangle, gain: 0.3), Note(1568, 0.05, .triangle, gain: 0.3)]
        case .zap:
            notes = [Note(1900, 0.16, .square, gain: 0.22, to: 160)]
        case .success:
            notes = [
                Note(392, 0.09), Note(523.25, 0.09), Note(659.25, 0.09), Note(783.99, 0.12),
                Note(0, 0.05), Note(659.25, 0.09), Note(783.99, 0.09),
                Note(1046.5, 0.45, .triangle, gain: 0.55),
            ]
        case .error:
            notes = [Note(160, 0.12, .square, gain: 0.3), Note(0, 0.04), Note(120, 0.2, .square, gain: 0.3)]
        case .turbo:
            notes = [Note(110, 0.55, .saw, gain: 0.3, to: 1400), Note(1400, 0.12, .noise, gain: 0.2, to: 300)]
        case .whoosh:
            notes = [Note(300, 0.25, .noise, gain: 0.18, to: 1200)]
        case .undo:
            notes = [Note(1046.5, 0.05, .triangle, gain: 0.3), Note(783.99, 0.05, .triangle, gain: 0.3), Note(523.25, 0.09, .triangle, gain: 0.3)]
        }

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
                    case .noise:
                        // Ruído "chiptune": troca de valor numa frequência que pode subir/descer.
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
