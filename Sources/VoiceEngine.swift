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

/// De onde vem a voz.
enum VoiceSource: String, CaseIterable, Identifiable {
    case offline, gemini
    var id: String { rawValue }
    var label: String { self == .offline ? "No Mac (offline)" : "Gemini (nuvem)" }
    var symbol: String { self == .offline ? "desktopcomputer" : "cloud.fill" }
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

    var source: VoiceSource {
        get { VoiceSource(rawValue: UserDefaults.standard.string(forKey: "voiceSource") ?? "") ?? .offline }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "voiceSource"); objectWillChange.send() }
    }

    var geminiVoice: String {
        get { UserDefaults.standard.string(forKey: "geminiVoice") ?? "Kore" }
        set { UserDefaults.standard.set(newValue, forKey: "geminiVoice"); objectWillChange.send() }
    }

    var geminiStyle: GeminiStyle {
        get { GeminiStyle(rawValue: UserDefaults.standard.string(forKey: "geminiStyle") ?? "") ?? .calm }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "geminiStyle"); objectWillChange.send() }
    }

    var customStyle: String {
        get { UserDefaults.standard.string(forKey: "geminiCustomStyle") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "geminiCustomStyle"); objectWillChange.send() }
    }

    /// Ajustes finos (valem para todas as vozes).
    var speed: Double {
        get { UserDefaults.standard.object(forKey: "voiceSpeed") as? Double ?? 1.0 }
        set { UserDefaults.standard.set(newValue, forKey: "voiceSpeed"); objectWillChange.send() }
    }
    var pitchCents: Double {
        get { UserDefaults.standard.object(forKey: "voicePitch") as? Double ?? 0 }
        set { UserDefaults.standard.set(newValue, forKey: "voicePitch"); objectWillChange.send() }
    }
    var volume: Double {
        get { UserDefaults.standard.object(forKey: "voiceVolume") as? Double ?? 0.9 }
        set { UserDefaults.standard.set(newValue, forKey: "voiceVolume"); objectWillChange.send() }
    }

    var geminiStylePrompt: String {
        let base = geminiStyle == .custom ? customStyle : geminiStyle.prompt
        return base.isEmpty ? "português do Brasil" : base + ", em português do Brasil"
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
        // Se a saída de áudio mudar (fone, caixa de som), o grafo é refeito com segurança.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.player.stop()
                self.engine.stop()
            }
        }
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
        if v == nil, source == .gemini, GeminiAI.shared.hasKey {
            speakGemini(text, effect: fx, gen: gen, fallback: choice)
        } else if choice.isNeural, isAvailable(choice) {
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

    /// Fala com uma voz do Gemini (sem mudar a voz escolhida). Usado para ouvir as vozes nos Ajustes.
    func sampleGemini(_ name: String) {
        generation += 1
        let gen = generation
        stopAll()
        speakGemini("Oi, Micael! Eu sou a voz \(name). Bora deixar esse Mac voando?", effect: .natural, gen: gen, fallback: voice, voiceName: name)
    }

    // MARK: Gemini (nuvem, com a chave do Micael)

    private func speakGemini(_ text: String, effect fx: VoiceEffect, gen: Int, fallback: VoiceChoice, voiceName: String? = nil) {
        let name = voiceName ?? geminiVoice
        let style = geminiStylePrompt
        let key = SHA256.hash(data: Data("gemini|\(name)|\(style)|v1|\(text)".utf8)).map { String(format: "%02x", $0) }.joined()
        let out = cacheDir.appendingPathComponent("\(key).wav")
        if FileManager.default.fileExists(atPath: out.path) {
            playFile(out, effect: fx, gen: gen)
            return
        }
        isGenerating = true
        Task {
            do {
                let wav = try await GeminiAI.shared.speech(text, voice: name, style: style)
                try wav.write(to: out, options: .atomic)
                isGenerating = false
                guard gen == generation else { return }
                lastError = nil
                playFile(out, effect: fx, gen: gen)
            } catch {
                isGenerating = false
                guard gen == generation else { return }
                lastError = "Voz do Gemini: \(error.localizedDescription) Usei a voz do Mac."
                if fallback.isNeural, isAvailable(fallback) {
                    speakNeural(text, choice: fallback, effect: fx, gen: gen)
                } else {
                    speakSystem(text, effect: fx, gen: gen)
                }
            }
        }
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

    /// Formato fixo do grafo de áudio (estéreo, 44,1 kHz, float). Tudo é convertido para ele antes de tocar,
    /// assim o grafo é ligado uma vez só e nunca muda de formato (era isso que derrubava o app).
    private let graphFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    private func configureOnce() {
        guard connectedFormat == nil else { return }
        engine.connect(player, to: pitch, format: graphFormat)
        engine.connect(pitch, to: metal, format: graphFormat)
        engine.connect(metal, to: room, format: graphFormat)
        engine.connect(room, to: engine.mainMixerNode, format: graphFormat)
        connectedFormat = graphFormat
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == graphFormat { return buffer }
        guard buffer.frameLength > 0, let converter = AVAudioConverter(from: buffer.format, to: graphFormat) else { return nil }
        let ratio = graphFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: graphFormat, frameCapacity: capacity) else { return nil }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if fed {
                inputStatus.pointee = .endOfStream
                return nil
            }
            fed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, out.frameLength > 0 else { return nil }
        return out
    }

    private func play(_ buffers: [AVAudioPCMBuffer], effect fx: VoiceEffect) {
        let converted = buffers.compactMap { convert($0) }
        guard !converted.isEmpty else { return }
        configureOnce()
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
        // Ajustes do Micael por cima do efeito.
        pitch.pitch = Float(max(-1200, min(1200, Double(pitch.pitch) + pitchCents)))
        pitch.rate = Float(max(0.5, min(2.0, Double(pitch.rate) * speed)))
        player.volume = Float(max(0, min(1, volume)))
        if !engine.isRunning {
            engine.prepare()
            do { try engine.start() } catch { lastError = "Não consegui tocar o áudio."; return }
        }
        for b in converted { player.scheduleBuffer(b, completionHandler: nil) }
        player.play()
    }
}

// MARK: - Tela de escolha da voz

struct VoicePicker: View {
    let theme: Theme
    @ObservedObject private var voice = MascotVoice.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VoiceSourcePicker(theme: theme)
            if voice.source == .gemini {
                GeminiVoicePanel(theme: theme)
            }
            Text(voice.source == .gemini ? "VOZ RESERVA (sem internet)" : "VOZES DO MAC")
                .font(.mono(10, .bold)).foregroundColor(theme.dim)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(VoiceChoice.allCases) { v in
                    let selected = voice.voice == v
                    let locked = !Unlocks.voice(v)
                    let available = voice.isAvailable(v) && !locked
                    Button {
                        guard available else { SoundFX.shared.play(.error); return }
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
                                Text(locked ? "🔒 Libera no nível \(Unlocks.voiceLevel(v)) ou num baú" : v.tagline).font(.mono(9)).foregroundColor(theme.dim).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "play.circle.fill").foregroundColor(theme.primary.opacity(0.8))
                        }
                        .padding(10)
                        .neonPanel(theme, color: selected ? theme.secondary : nil, glow: selected)
                        .opacity(available ? 1 : 0.4)
                    }
                    .buttonStyle(.plain)
                    .help(available ? "Ouvir e usar a voz \(v.name)" : (locked ? "Voz bloqueada: suba de patente ou abra um baú" : "Voz indisponível nesta instalação"))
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
            VoiceTuning(theme: theme)
            if let err = voice.lastError {
                Text(err).font(.mono(10)).foregroundColor(theme.danger)
            }
        }
    }
}

// MARK: - Fonte da voz, vozes do Gemini e ajustes

struct VoiceSourcePicker: View {
    let theme: Theme
    @ObservedObject private var voice = MascotVoice.shared
    @ObservedObject private var ai = GeminiAI.shared

    var body: some View {
        HStack(spacing: 12) {
            ForEach(VoiceSource.allCases) { src in
                let on = voice.source == src
                Button {
                    SoundFX.shared.play(.toggle)
                    voice.source = src
                    if src == .gemini && ai.hasKey { voice.sample() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: src.symbol).font(.system(size: 22, weight: .bold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(src.label).font(.mono(13, .black))
                            Text(src == .offline ? "Funciona sem internet" : (ai.hasKey ? "Vozes mais naturais do Google" : "Precisa da chave do Gemini"))
                                .font(.mono(9))
                                .opacity(0.8)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundColor(on ? theme.background : theme.text)
                    .background(RoundedRectangle(cornerRadius: 12).fill(on ? theme.primary : theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.primary.opacity(0.6), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct GeminiVoicePanel: View {
    let theme: Theme
    @ObservedObject private var voice = MascotVoice.shared
    @ObservedObject private var ai = GeminiAI.shared
    @State private var showFemale = true
    @State private var custom = MascotVoice.shared.customStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !ai.hasKey {
                Label("Cole a chave do Gemini na seção INTELIGÊNCIA ARTIFICIAL (logo acima) para usar estas vozes.", systemImage: "key.fill")
                    .font(.mono(11, .bold)).foregroundColor(theme.danger)
            }
            HStack(spacing: 10) {
                Text("VOZES DO GEMINI").font(.mono(10, .bold)).foregroundColor(theme.dim)
                Picker("", selection: $showFemale) {
                    Text("Femininas").tag(true)
                    Text("Masculinas").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                if voice.isGenerating { ProgressView().controlSize(.small) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                ForEach(GeminiVoice.all.filter { $0.female == showFemale }) { g in
                    let on = voice.geminiVoice == g.id
                    Button {
                        SoundFX.shared.play(.toggle)
                        voice.geminiVoice = g.id
                        if ai.hasKey { voice.sampleGemini(g.id) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: on ? "waveform.circle.fill" : "play.circle")
                                .font(.system(size: 20, weight: .bold))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(g.id).font(.mono(11, .black)).lineLimit(1).minimumScaleFactor(0.7)
                                Text(g.feel).font(.mono(9)).opacity(0.75)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .foregroundColor(on ? theme.background : theme.text)
                        .background(RoundedRectangle(cornerRadius: 10).fill(on ? theme.secondary : theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.secondary.opacity(0.5), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(!ai.hasKey)
                    .help("Ouvir e usar a voz \(g.id)")
                }
            }
            Text("JEITO DE FALAR").font(.mono(10, .bold)).foregroundColor(theme.dim)
            HStack(spacing: 8) {
                ForEach(GeminiStyle.allCases) { st in
                    let on = voice.geminiStyle == st
                    Button {
                        SoundFX.shared.play(.toggle)
                        voice.geminiStyle = st
                        if st != .custom && ai.hasKey { voice.sample() }
                    } label: {
                        Label(st.label, systemImage: st.symbol)
                            .font(.mono(11, .bold))
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .foregroundColor(on ? theme.background : theme.text)
                            .background(Capsule().fill(on ? theme.accent : theme.panel))
                            .overlay(Capsule().stroke(theme.accent.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            if voice.geminiStyle == .custom {
                HStack {
                    TextField("Ex.: empolgado como narrador de futebol", text: $custom)
                        .textFieldStyle(.roundedBorder)
                        .font(.mono(12))
                        .onSubmit { voice.customStyle = custom; voice.sample() }
                    Button("Ouvir") { voice.customStyle = custom; voice.sample() }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                }
            }
        }
        .padding(14)
        .neonPanel(theme, color: theme.secondary, glow: false)
    }
}

struct VoiceTuning: View {
    let theme: Theme
    @ObservedObject private var voice = MascotVoice.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AJUSTES DA VOZ").font(.mono(10, .bold)).foregroundColor(theme.dim)
            slider("tortoise.fill", "hare.fill", "Velocidade", value: Binding(get: { voice.speed }, set: { voice.speed = $0 }), range: 0.7...1.4, display: String(format: "%.0f%%", voice.speed * 100))
            slider("arrow.down", "arrow.up", "Tom", value: Binding(get: { voice.pitchCents }, set: { voice.pitchCents = $0 }), range: -600...600, display: voice.pitchCents == 0 ? "normal" : String(format: "%+.0f", voice.pitchCents / 100))
            slider("speaker.fill", "speaker.wave.3.fill", "Volume", value: Binding(get: { voice.volume }, set: { voice.volume = $0 }), range: 0.1...1, display: String(format: "%.0f%%", voice.volume * 100))
            HStack(spacing: 10) {
                Button { voice.sample() } label: { Label("Testar a voz", systemImage: "play.fill") }
                    .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true))
                Button("Voltar ao padrão") {
                    voice.speed = 1
                    voice.pitchCents = 0
                    voice.volume = 0.9
                }
                .buttonStyle(NeonButtonStyle(color: theme.dim))
            }
        }
    }

    private func slider(_ lo: String, _ hi: String, _ title: String, value: Binding<Double>, range: ClosedRange<Double>, display: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.mono(11, .bold)).foregroundColor(theme.text).frame(width: 90, alignment: .leading)
            Image(systemName: lo).foregroundColor(theme.dim)
            Slider(value: value, in: range).frame(maxWidth: 260)
            Image(systemName: hi).foregroundColor(theme.dim)
            Text(display).font(.mono(11, .bold)).foregroundColor(theme.primary).frame(width: 60, alignment: .leading)
        }
    }
}
