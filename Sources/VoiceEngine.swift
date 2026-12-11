import SwiftUI
import AppKit
import AVFoundation
import CryptoKit

// MARK: - Vozes

/// Vozes neurais (offline, dentro do app) + a voz do sistema.
enum VoiceChoice: String, CaseIterable, Identifiable {
    case dii, miro, cadu, faber, jeff, system

    var id: String { rawValue }
    var name: String {
        switch self {
        case .dii: return "Dii"
        case .miro: return "Miro"
        case .cadu: return "Cadu"
        case .faber: return "Faber"
        case .jeff: return "Jeff"
        case .system: return "Sistema"
        }
    }
    var tagline: String {
        switch self {
        case .dii: return "Feminina, viva e expressiva"
        case .miro: return "Grave e calma, estilo Jarvis"
        case .cadu: return "Masculina, firme"
        case .faber: return "Masculina, clara e simpática"
        case .jeff: return "Masculina, descontraída"
        case .system: return "Voz do macOS"
        }
    }
    var symbol: String {
        switch self {
        case .dii: return "person.crop.circle.fill"
        case .miro: return "brain.head.profile"
        case .cadu: return "person.fill"
        case .faber: return "face.smiling.inverse"
        case .jeff: return "music.mic"
        case .system: return "apple.logo"
        }
    }
    var isNeural: Bool { self != .system }
}

/// Efeito por cima da voz.
enum VoiceEffect: String, CaseIterable, Identifiable {
    case natural, jarvis, robot
    var id: String { rawValue }
    var label: String {
        switch self {
        case .natural: return "Natural"
        case .jarvis: return "Jarvis"
        case .robot: return "Robozinho"
        }
    }
    var symbol: String {
        switch self {
        case .natural: return "waveform"
        case .jarvis: return "sparkles"
        case .robot: return "cpu"
        }
    }
}

@MainActor
final class MascotVoice: ObservableObject {
    static let shared = MascotVoice()
    @Published private(set) var isGenerating = false
    @Published private(set) var lastError: String?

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

    var voice: VoiceChoice {
        get { VoiceChoice(rawValue: UserDefaults.standard.string(forKey: "voiceChoice") ?? "") ?? .miro }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "voiceChoice"); objectWillChange.send() }
    }

    var effect: VoiceEffect {
        get { VoiceEffect(rawValue: UserDefaults.standard.string(forKey: "voiceEffect") ?? "") ?? .jarvis }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "voiceEffect"); objectWillChange.send() }
    }

    private var helperURL: URL? { Bundle.main.url(forAuxiliaryExecutable: "turbovoice") }
    private var voicesDir: URL? { Bundle.main.resourceURL?.appendingPathComponent("Voices", isDirectory: true) }

    func isAvailable(_ v: VoiceChoice) -> Bool {
        guard v.isNeural else { return true }
        guard let h = helperURL, let dir = voicesDir else { return false }
        return FileManager.default.isExecutableFile(atPath: h.path)
            && FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(v.rawValue)/model.onnx").path)
    }

    private let cacheDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("com.turboclean.app/voz", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private init() {
        engine.attach(player)
        engine.attach(pitch)
        engine.attach(metal)
        engine.attach(room)
    }

    func sample(_ v: VoiceChoice? = nil, effect e: VoiceEffect? = nil) {
        let fx = e ?? effect
        let text: String
        switch fx {
        case .jarvis: text = "Olá, Micael. Sistemas verificados. Estou de olho no seu Mac, pode contar comigo."
        case .robot: text = "Oi, Micael! Robô pronto pra ação. Bora caçar lixo e deixar esse Mac voando?"
        case .natural: text = "E aí, Micael! Encontrei bastante lixo escondido. Quer que eu limpe agora?"
        }
        say(text, force: true, voice: v, effect: fx)
    }

    func say(_ text: String, force: Bool = false, voice v: VoiceChoice? = nil, effect e: VoiceEffect? = nil) {
        guard enabled || force else { return }
        let choice = v ?? voice
        let fx = e ?? effect
        generation += 1
        let gen = generation
        stopAll()
        if choice.isNeural, isAvailable(choice) {
            speakNeural(text, choice: choice, effect: fx, gen: gen)
        } else {
            speakSystem(text, effect: fx, gen: gen)
        }
    }

    private func stopAll() {
        synth.stopSpeaking(at: .immediate)
        player.stop()
        pending = []
    }

    // MARK: Neural (sherpa-onnx + Piper, roda no próprio Mac, sem internet)

    private func speakNeural(_ text: String, choice: VoiceChoice, effect fx: VoiceEffect, gen: Int) {
        guard let helper = helperURL, let dir = voicesDir else { return }
        let length: Double
        switch fx {
        case .jarvis: length = 1.06
        case .robot: length = 0.94
        case .natural: length = 1.0
        }
        let key = SHA256.hash(data: Data("\(choice.rawValue)|\(length)|v2|\(text)".utf8)).map { String(format: "%02x", $0) }.joined()
        let out = cacheDir.appendingPathComponent("\(key).wav")
        if FileManager.default.fileExists(atPath: out.path) {
            playFile(out, effect: fx, gen: gen)
            return
        }
        isGenerating = true
        let voiceDir = dir.appendingPathComponent(choice.rawValue, isDirectory: true)
        let args = [
            "--vits-model=\(voiceDir.appendingPathComponent("model.onnx").path)",
            "--vits-tokens=\(voiceDir.appendingPathComponent("tokens.txt").path)",
            "--vits-data-dir=\(dir.appendingPathComponent("espeak-ng-data").path)",
            "--vits-length-scale=\(length)",
            "--vits-noise-scale=0.75",
            "--vits-noise-scale-w=0.9",
            "--num-threads=2",
            "--output-filename=\(out.path)",
            text,
        ]
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = helper
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            var ok = false
            do {
                try p.run()
                p.waitUntilExit()
                ok = p.terminationStatus == 0 && FileManager.default.fileExists(atPath: out.path)
            } catch {
                ok = false
            }
            DispatchQueue.main.async {
                self.isGenerating = false
                guard gen == self.generation else { return }
                if ok {
                    self.lastError = nil
                    self.playFile(out, effect: fx, gen: gen)
                } else {
                    self.lastError = "A voz neural não abriu; usei a voz do sistema."
                    self.speakSystem(text, effect: fx, gen: gen)
                }
            }
        }
    }

    private func playFile(_ url: URL, effect fx: VoiceEffect, gen: Int) {
        guard let file = try? AVAudioFile(forReading: url),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return }
        do { try file.read(into: buf) } catch { return }
        play([buf], effect: fx)
    }

    // MARK: Voz do sistema (reserva)

    private func speakSystem(_ text: String, effect fx: VoiceEffect, gen: Int) {
        let u = AVSpeechUtterance(string: text)
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "pt-BR" }
        u.voice = voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "pt-BR")
        u.rate = fx == .jarvis ? 0.47 : 0.5
        synth.write(u) { [weak self] buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            DispatchQueue.main.async {
                guard let self = self, gen == self.generation else { return }
                if pcm.frameLength == 0 {
                    self.play(self.pending, effect: fx)
                    self.pending = []
                } else {
                    self.pending.append(pcm)
                }
            }
        }
    }

    // MARK: Efeitos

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

    private func play(_ buffers: [AVAudioPCMBuffer], effect fx: VoiceEffect) {
        guard let first = buffers.first else { return }
        if connectedFormat != first.format { configure(first.format) }
        switch fx {
        case .natural:
            pitch.pitch = 0
            pitch.rate = 1
            metal.wetDryMix = 0
            room.loadFactoryPreset(.smallRoom)
            room.wetDryMix = 4
        case .jarvis:
            pitch.pitch = -40
            pitch.rate = 1
            metal.delayTime = 0.004
            metal.feedback = 15
            metal.lowPassCutoff = 12000
            metal.wetDryMix = 10
            room.loadFactoryPreset(.mediumHall)
            room.wetDryMix = 16
        case .robot:
            pitch.pitch = 250
            pitch.rate = 1.03
            metal.delayTime = 0.008
            metal.feedback = 55
            metal.lowPassCutoff = 9500
            metal.wetDryMix = 30
            room.loadFactoryPreset(.smallRoom)
            room.wetDryMix = 6
        }
        if !engine.isRunning { try? engine.start() }
        for b in buffers { player.scheduleBuffer(b, completionHandler: nil) }
        player.play()
    }
}

// MARK: - Tela de escolha da voz

struct VoicePicker: View {
    let theme: Theme
    @ObservedObject private var voice = MascotVoice.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(VoiceChoice.allCases) { v in
                    let selected = voice.voice == v
                    let available = voice.isAvailable(v)
                    Button {
                        guard available else { return }
                        SoundFX.shared.play(.toggle)
                        voice.voice = v
                        voice.sample(v)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: v.symbol)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(selected ? theme.secondary : theme.primary)
                                .neonGlow(selected ? theme.secondary : .clear, radius: 6)
                                .frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(v.name).font(.mono(13, .black)).foregroundColor(theme.text)
                                    if v.isNeural {
                                        Text("IA").font(.mono(8, .black)).foregroundColor(theme.background)
                                            .padding(.horizontal, 4).padding(.vertical, 1)
                                            .background(Capsule().fill(theme.primary))
                                    }
                                }
                                Text(v.tagline).font(.mono(9)).foregroundColor(theme.dim).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "play.circle.fill").foregroundColor(theme.primary.opacity(0.8))
                        }
                        .padding(10)
                        .neonPanel(theme, color: selected ? theme.secondary : nil, glow: selected)
                        .opacity(available ? 1 : 0.4)
                    }
                    .buttonStyle(.plain)
                    .help(available ? "Ouvir e usar a voz \(v.name)" : "Voz indisponível nesta instalação")
                }
            }
            HStack(spacing: 10) {
                Text("EFEITO").font(.mono(10, .bold)).foregroundColor(theme.dim)
                ForEach(VoiceEffect.allCases) { e in
                    let on = voice.effect == e
                    Button {
                        SoundFX.shared.play(.toggle)
                        voice.effect = e
                        voice.sample(effect: e)
                    } label: {
                        Label(e.label, systemImage: e.symbol)
                            .font(.mono(11, .bold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundColor(on ? theme.background : theme.text)
                            .background(Capsule().fill(on ? theme.primary : theme.panel))
                            .overlay(Capsule().stroke(theme.primary.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                if voice.isGenerating {
                    ProgressView().controlSize(.small)
                }
                HelpButton(theme: theme, text: "As vozes com o selo IA são vozes neurais que rodam no próprio Mac, sem internet. Clique numa voz para ouvir. O efeito muda o jeito: Natural (voz pura), Jarvis (calma, com eco de sala de comando) e Robozinho (brilho metálico leve). A primeira fala de cada frase leva um segundinho, depois fica guardada.")
            }
            if let err = voice.lastError {
                Text(err).font(.mono(10)).foregroundColor(theme.danger)
            }
        }
    }
}
