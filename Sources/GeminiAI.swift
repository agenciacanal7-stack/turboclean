import SwiftUI
import AppKit
import Security

// MARK: - Cofre (Keychain) para a chave da API

/// A chave do Gemini fica no Keychain do Mac, nunca em arquivo nem no código.
enum Keychain {
    static let service = "com.turboclean.app.gemini"

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        delete(account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Cliente do Gemini

struct GeminiError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct AITurn: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

/// Personalidades desbloqueáveis no Fliperama para o Robô IA (Gemini).
enum AIPersona: String, CaseIterable, Identifiable {
    case calm, jarvis, retro80s, zen, hacker

    var id: String { rawValue }

    var label: String {
        switch self {
        case .calm: return "Turbo Calmo"
        case .jarvis: return "Jarvis Executivo"
        case .retro80s: return "Fliperama 80s"
        case .zen: return "Coach Zen"
        case .hacker: return "Hacker Sarcástico"
        }
    }

    var subtitle: String {
        switch self {
        case .calm: return "Padrão gentil, claro e sem pressa"
        case .jarvis: return "Elegante, estratégico e objetivo como um mordomo IA"
        case .retro80s: return "Energia de locutor de fliperama dos anos 80"
        case .zen: return "Respiração, foco e organização minimalista"
        case .hacker: return "Humor ácido de terminal, direto ao ponto"
        }
    }

    var symbol: String {
        switch self {
        case .calm: return "cpu.fill"
        case .jarvis: return "brain.head.profile"
        case .retro80s: return "gamecontroller.fill"
        case .zen: return "leaf.fill"
        case .hacker: return "terminal.fill"
        }
    }

    var shopPrice: Int? {
        switch self {
        case .calm: return nil
        case .retro80s: return 140
        case .zen: return 140
        case .jarvis: return 180
        case .hacker: return 220
        }
    }

    var instruction: String {
        switch self {
        case .calm:
            return ""
        case .jarvis:
            return "\nPersonalidade ativa: JARVIS EXECUTIVO — fale como um assistente de elite britânico adaptado ao português do Brasil (chame o Micael de 'Senhor' de forma leve e cordial, mantenha precisão executiva e calma absoluta)."
        case .retro80s:
            return "\nPersonalidade ativa: FLIPERAMA ANOS 80 — use energia divertida de apresentador de arcade retrô (use termos leves como 'Player 1', 'combo', 'fase limpa', 'high score'), sem perder a clareza nem alongar o texto."
        case .zen:
            return "\nPersonalidade ativa: COACH ZEN — fale com serenidade minimalista, incentivando paz mental e espaço limpo no Mac, sem pressa nem ansiedade."
        case .hacker:
            return "\nPersonalidade ativa: HACKER SARCÁSTICO — use humor ácido e inteligente sobre caches gigantes e apps folgados, com gírias sutis de dev, mas sempre respeitoso, útil e curto."
        }
    }
}

/// Integração com a API do Google Gemini (texto e voz).
/// A chave é do próprio Micael e fica no Keychain. Só nomes, tamanhos e números são enviados, nunca o conteúdo de arquivos.
@MainActor
final class GeminiAI: ObservableObject {
    static let shared = GeminiAI()

    @Published private(set) var hasKey = false
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "aiEnabled") }
    }
    @Published var persona: AIPersona {
        didSet { UserDefaults.standard.set(persona.rawValue, forKey: "aiPersona") }
    }
    @Published private(set) var lastTextModel: String?
    @Published private(set) var lastTTSModel: String?

    private var cachedKey: String?
    private static let keyAccount = "gemini-api-key"
    private static let base = "https://generativelanguage.googleapis.com/v1beta/models/"

    /// Modelos tentados em ordem (o primeiro que responder fica guardado). Se o Google aposentar um, o app pula para o próximo.
    static let textModels = ["gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-flash-latest"]
    static let ttsModels = ["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts", "gemini-2.5-flash-preview-tts", "gemini-2.5-pro-preview-tts"]

    static let systemPrompt = """
    Você é o TURBO, o robô assistente do app TurboClean, que limpa e organiza o Mac Mini M1 do Micael.
    Fale sempre em português do Brasil, de um jeito simples, gentil e calmo.
    O Micael tem TDAH e ansiedade: responda curto e direto, no máximo 6 itens, frases curtas, um passo de cada vez.
    Comece com uma linha de resumo. Use os marcadores ✅ (pode tirar sem medo), ⚠️ (revise antes) e ⛔ (não mexa) quando falar de arquivos ou apps.
    Nunca invente arquivos ou números que não estão nos dados. Se não souber, diga que não sabe.
    Nunca sugira comandos perigosos no Terminal (como rm -rf ou sudo). Prefira as ferramentas do próprio TurboClean.
    Ferramentas do TurboClean: Limpeza, Robô IA, Turbo de 1 botão, Pesados & Clones (Grandes, Duplicados, Fotos Parecidas e Cópias entre Discos), Organizar (com Busca IA por conteúdo/OCR), Mudança HD, Desinstalar, Desempenho, Manutenção (Inicialização, Saúde do Disco, Oficina e Modo Mac Novo) e OFFTime.
    """

    var activeSystemPrompt: String {
        Self.systemPrompt + persona.instruction
    }

    private init() {
        enabled = UserDefaults.standard.object(forKey: "aiEnabled") as? Bool ?? true
        persona = AIPersona(rawValue: UserDefaults.standard.string(forKey: "aiPersona") ?? "") ?? .calm
        cachedKey = Keychain.read(Self.keyAccount)
        hasKey = !(cachedKey ?? "").isEmpty
    }

    var isReady: Bool { enabled && hasKey }

    /// Mostra só o começo e o fim da chave.
    var maskedKey: String {
        guard let k = cachedKey, k.count > 10 else { return "" }
        return String(k.prefix(6)) + "••••••" + String(k.suffix(4))
    }

    func setKey(_ raw: String) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        Keychain.save(key, account: Self.keyAccount)
        cachedKey = key
        hasKey = true
        objectWillChange.send()
    }

    func removeKey() {
        Keychain.delete(Self.keyAccount)
        cachedKey = nil
        hasKey = false
    }

    // MARK: Texto

    func ask(
        _ prompt: String,
        history: [AITurn] = [],
        system: String? = nil,
        jsonMode: Bool = false,
        temperature: Double = 0.6
    ) async throws -> String {
        guard let key = cachedKey, !key.isEmpty else {
            throw GeminiError(message: "Falta colar a chave do Gemini em Ajustes → Inteligência Artificial.")
        }
        var contents: [[String: Any]] = history.suffix(12).map { turn in
            ["role": turn.fromUser ? "user" : "model", "parts": [["text": turn.text]]]
        }
        contents.append(["role": "user", "parts": [["text": prompt]]])
        var genConfig: [String: Any] = [
            "temperature": temperature,
            "maxOutputTokens": 2048,
        ]
        if jsonMode {
            genConfig["responseMimeType"] = "application/json"
        }
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": system ?? activeSystemPrompt]]],
            "contents": contents,
            "generationConfig": genConfig,
        ]
        var models = Self.textModels
        if let remembered = UserDefaults.standard.string(forKey: "geminiTextModel"), let i = models.firstIndex(of: remembered) {
            models.remove(at: i)
            models.insert(remembered, at: 0)
        }
        var lastError: Error = GeminiError(message: "Não consegui falar com o Gemini.")
        for model in models {
            do {
                let json = try await post(model: model, body: body, key: key)
                let text = Self.extractText(json)
                guard !text.isEmpty else {
                    throw GeminiError(message: "O Gemini não respondeu desta vez. Tente de novo.")
                }
                UserDefaults.standard.set(model, forKey: "geminiTextModel")
                lastTextModel = model
                return text
            } catch let e as HTTPProblem {
                lastError = e
                if e.tryNextModel { continue }
                throw e
            }
        }
        throw lastError
    }

    /// Solicita resposta estruturada em JSON nativo (`responseMimeType: application/json`) e decodifica direto para `T`.
    func askJSON<T: Decodable>(
        _ type: T.Type,
        prompt: String,
        system: String? = nil,
        temperature: Double = 0.2
    ) async throws -> T {
        let raw = try await ask(prompt, history: [], system: system, jsonMode: true, temperature: temperature)
        let cleaned = Self.stripJSONFences(raw)
        guard let data = cleaned.data(using: .utf8) else {
            throw GeminiError(message: "Resposta JSON inválida do Gemini.")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw GeminiError(message: "Não consegui interpretar o JSON do Gemini.")
        }
    }

    private static func stripJSONFences(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let nl = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: nl)...])
            }
            if s.hasSuffix("```") {
                s = String(s.dropLast(3))
            }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// Confere se a chave funciona.
    func test() async -> (ok: Bool, message: String) {
        do {
            let r = try await ask("Responda só: Conexão OK! e um emoji de robô.")
            return (true, r.trimmingCharacters(in: .whitespacesAndNewlines) + "  (modelo: \(lastTextModel ?? "?"))")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: Voz (Gemini TTS)

    /// Gera a fala e devolve um arquivo WAV (24 kHz, mono).
    func speech(_ text: String, voice: String, style: String) async throws -> Data {
        guard let key = cachedKey, !key.isEmpty else {
            throw GeminiError(message: "Falta a chave do Gemini.")
        }
        var models = Self.ttsModels
        if let remembered = UserDefaults.standard.string(forKey: "geminiTTSModel"), let i = models.firstIndex(of: remembered) {
            models.remove(at: i)
            models.insert(remembered, at: 0)
        }
        var lastError: Error = GeminiError(message: "Não consegui gerar a voz.")
        for model in models {
            // Só o texto final: instruções de estilo no prompt eram lidas em voz alta pelo modelo.
            let body: [String: Any] = [
                "contents": [["role": "user", "parts": [["text": text]]]],
                "generationConfig": [
                    "responseModalities": ["AUDIO"],
                    "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": voice]]],
                ],
            ]
            do {
                let json = try await post(model: model, body: body, key: key, timeout: 60)
                guard let (data, mime) = Self.extractAudio(json) else {
                    lastError = GeminiError(message: "O Gemini não devolveu áudio.")
                    continue
                }
                UserDefaults.standard.set(model, forKey: "geminiTTSModel")
                lastTTSModel = model
                return Self.asWAV(data, mime: mime)
            } catch let e as HTTPProblem {
                lastError = e
                if e.tryNextModel { continue }
                throw e
            }
        }
        throw lastError
    }

    // MARK: Rede

    struct HTTPProblem: LocalizedError {
        let status: Int
        let detail: String
        /// Modelo não existe / formato não aceito: vale tentar o próximo.
        var tryNextModel: Bool { status == 404 || status == 400 || status == 500 || status == 503 || status == 0 }
        var errorDescription: String? {
            switch status {
            case 401, 403: return "A chave do Gemini não foi aceita. Confira em Ajustes → Inteligência Artificial."
            case 429: return "O limite grátis do Gemini acabou por agora. Tente de novo daqui a pouco."
            case 0: return "Sem internet ou o Google não respondeu."
            default: return "Gemini respondeu erro \(status). \(detail)"
            }
        }
    }

    private func post(model: String, body: [String: Any], key: String, timeout: TimeInterval = 40) async throws -> [String: Any] {
        guard let url = URL(string: Self.base + model + ":generateContent") else {
            throw HTTPProblem(status: 404, detail: "")
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw HTTPProblem(status: 0, detail: error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200 else {
            let msg = ((json["error"] as? [String: Any])?["message"] as? String) ?? ""
            // Chave errada às vezes vem como 400 "API key not valid".
            if status == 400 && msg.localizedCaseInsensitiveContains("API key") {
                throw HTTPProblem(status: 401, detail: msg)
            }
            throw HTTPProblem(status: status, detail: String(msg.prefix(160)))
        }
        return json
    }

    private static func parts(_ json: [String: Any]) -> [[String: Any]] {
        guard let cands = json["candidates"] as? [[String: Any]],
              let content = cands.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else { return [] }
        return parts
    }

    static func extractText(_ json: [String: Any]) -> String {
        parts(json)
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func extractAudio(_ json: [String: Any]) -> (Data, String)? {
        for p in parts(json) {
            let inline = (p["inlineData"] as? [String: Any]) ?? (p["inline_data"] as? [String: Any])
            if let inline, let b64 = inline["data"] as? String, let data = Data(base64Encoded: b64), !data.isEmpty {
                let mime = (inline["mimeType"] as? String) ?? (inline["mime_type"] as? String) ?? ""
                return (data, mime)
            }
        }
        return nil
    }

    /// PCM cru (16 bits, mono) vira WAV. Se já vier com cabeçalho RIFF, fica como está.
    static func asWAV(_ data: Data, mime: String) -> Data {
        if data.count > 12, String(data: data.prefix(4), encoding: .ascii) == "RIFF" { return data }
        var rate: UInt32 = 24_000
        if let r = mime.range(of: "rate=") {
            let digits = mime[r.upperBound...].prefix { $0.isNumber }
            if let v = UInt32(digits) { rate = v }
        }
        var header = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; header.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; header.append(Data(bytes: &x, count: 2)) }
        header.append("RIFF".data(using: .ascii)!)
        u32(UInt32(36 + data.count))
        header.append("WAVEfmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        header.append("data".data(using: .ascii)!)
        u32(UInt32(data.count))
        return header + data
    }
}

// MARK: - Vozes do Gemini

struct GeminiVoice: Identifiable, Hashable {
    let id: String
    let feel: String
    let female: Bool

    static let all: [GeminiVoice] = [
        .init(id: "Kore", feel: "Firme", female: true),
        .init(id: "Aoede", feel: "Leve", female: true),
        .init(id: "Leda", feel: "Jovem", female: true),
        .init(id: "Zephyr", feel: "Brilhante", female: true),
        .init(id: "Sulafat", feel: "Acolhedora", female: true),
        .init(id: "Vindemiatrix", feel: "Gentil", female: true),
        .init(id: "Achernar", feel: "Suave", female: true),
        .init(id: "Despina", feel: "Macia", female: true),
        .init(id: "Callirrhoe", feel: "Tranquila", female: true),
        .init(id: "Autonoe", feel: "Brilhante", female: true),
        .init(id: "Erinome", feel: "Clara", female: true),
        .init(id: "Laomedeia", feel: "Animada", female: true),
        .init(id: "Gacrux", feel: "Madura", female: true),
        .init(id: "Pulcherrima", feel: "Direta", female: true),
        .init(id: "Puck", feel: "Animado", female: false),
        .init(id: "Charon", feel: "Informativo", female: false),
        .init(id: "Fenrir", feel: "Empolgado", female: false),
        .init(id: "Orus", feel: "Firme", female: false),
        .init(id: "Iapetus", feel: "Claro", female: false),
        .init(id: "Algieba", feel: "Macio", female: false),
        .init(id: "Algenib", feel: "Rouco", female: false),
        .init(id: "Achird", feel: "Amigável", female: false),
        .init(id: "Sadaltager", feel: "Sabichão", female: false),
        .init(id: "Sadachbia", feel: "Vivo", female: false),
        .init(id: "Zubenelgenubi", feel: "Descontraído", female: false),
        .init(id: "Umbriel", feel: "Tranquilo", female: false),
        .init(id: "Enceladus", feel: "Sussurrado", female: false),
        .init(id: "Rasalgethi", feel: "Informativo", female: false),
        .init(id: "Alnilam", feel: "Firme", female: false),
        .init(id: "Schedar", feel: "Equilibrado", female: false),
    ]
}

enum GeminiStyle: String, CaseIterable, Identifiable {
    case calm, cheerful, jarvis, radio, whisper, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .calm: return "Calmo"
        case .cheerful: return "Animado"
        case .jarvis: return "Jarvis"
        case .radio: return "Locutor retrô"
        case .whisper: return "Sussurro"
        case .custom: return "Meu jeito"
        }
    }
    var symbol: String {
        switch self {
        case .calm: return "leaf.fill"
        case .cheerful: return "face.smiling.inverse"
        case .jarvis: return "brain.head.profile"
        case .radio: return "radio.fill"
        case .whisper: return "moon.zzz.fill"
        case .custom: return "pencil.and.outline"
        }
    }
    var prompt: String {
        switch self {
        case .calm: return "calmo, acolhedor e tranquilo, ritmo sem pressa"
        case .cheerful: return "animado e alegre, com energia de apresentador de fliperama"
        case .jarvis: return "assistente de IA elegante, calmo, confiante e um pouco grave"
        case .radio: return "locutor de rádio dos anos 80, dramático e divertido"
        case .whisper: return "sussurrando suavemente, bem relaxante"
        case .custom: return ""
        }
    }
}

// MARK: - Respostas da IA (janela)

/// Conversa curta com o Gemini (usada no Robô IA e nos botões "IA" das ferramentas).
@MainActor
final class AIChat: ObservableObject {
    @Published private(set) var turns: [AITurn] = []
    @Published private(set) var isThinking = false
    @Published var error: String?
    var speakAnswers = UserDefaults.standard.object(forKey: "aiSpeak") as? Bool ?? false

    func send(_ text: String, context: String? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isThinking else { return }
        let history = turns
        turns.append(AITurn(fromUser: true, text: clean))
        let prompt = context.map { "DADOS DO MAC AGORA:\n\($0)\n\nPERGUNTA: \(clean)" } ?? clean
        run(prompt, history: history)
    }

    /// Pergunta com dados de uma ferramenta, sem mostrar o texto técnico na conversa.
    func analyze(title: String, prompt: String) {
        guard !isThinking else { return }
        turns = [AITurn(fromUser: true, text: title)]
        run(prompt, history: [])
    }

    func reset() { turns = []; error = nil }

    private func run(_ prompt: String, history: [AITurn]) {
        isThinking = true
        error = nil
        Task {
            do {
                let answer = try await GeminiAI.shared.ask(prompt, history: history)
                turns.append(AITurn(fromUser: false, text: answer))
                SoundFX.shared.play(.found)
                if speakAnswers { MascotVoice.shared.say(AIText.plain(answer), force: true) }
            } catch {
                self.error = error.localizedDescription
                SoundFX.shared.play(.error)
            }
            isThinking = false
        }
    }
}

enum AIText {
    /// Tira marcações de Markdown para a voz ler.
    static func plain(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "#", with: "")
        t = t.replacingOccurrences(of: "\n- ", with: "\n").replacingOccurrences(of: "\n* ", with: "\n")
        return String(t.prefix(1400))
    }

    static func attributed(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

struct AIBubble: View {
    let theme: Theme
    let turn: AITurn

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if turn.fromUser { Spacer(minLength: 60) }
            if !turn.fromUser {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(theme.background)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(theme.accent))
                    .neonGlow(theme.accent, radius: 4)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(AIText.attributed(turn.text))
                    .font(.system(size: 14, weight: turn.fromUser ? .semibold : .regular, design: .rounded))
                    .foregroundColor(turn.fromUser ? theme.background : theme.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !turn.fromUser {
                    HStack(spacing: 8) {
                        Button {
                            MascotVoice.shared.say(AIText.plain(turn.text), force: true)
                        } label: { Label("Ouvir", systemImage: "speaker.wave.2.fill") }
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(turn.text, forType: .string)
                            SoundFX.shared.play(.click)
                        } label: { Label("Copiar", systemImage: "doc.on.doc") }
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.accent))
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(turn.fromUser ? theme.primary : theme.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(turn.fromUser ? Color.clear : theme.accent.opacity(0.5), lineWidth: 1)
            )
            if !turn.fromUser { Spacer(minLength: 30) }
        }
    }
}

/// "Pensando…" com três luzes piscando (estilo painel antigo).
struct AIThinking: View {
    let theme: Theme
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { tl in
            let step = Int(tl.date.timeIntervalSinceReferenceDate * 4) % 3
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(i == step ? theme.accent : theme.dim.opacity(0.3)).frame(width: 10, height: 10)
                        .shadow(color: i == step ? theme.accent : .clear, radius: 5)
                }
                Text("O robô está pensando…").font(.mono(12, .bold)).foregroundColor(theme.dim)
            }
        }
    }
}

/// Botão "IA" que aparece nas ferramentas: manda um resumo dos dados para o Gemini e mostra a resposta.
struct AIAskButton: View {
    let theme: Theme
    let title: String
    let prompt: () -> String
    @State private var show = false

    var body: some View {
        Button {
            SoundFX.shared.play(.turbo)
            show = true
        } label: {
            Label(title, systemImage: "sparkles")
        }
        .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: true))
        .help("Pergunta para a inteligência artificial (Gemini). Envia só nomes, tamanhos e números.")
        .sheet(isPresented: $show) {
            AIAnswerSheet(theme: theme, title: title, prompt: prompt())
        }
    }
}

struct AIAnswerSheet: View {
    let theme: Theme
    let title: String
    let prompt: String
    @StateObject private var chat = AIChat()
    @ObservedObject private var ai = GeminiAI.shared
    @State private var followUp = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(theme.accent)
                    .neonGlow(theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.mono(18, .black)).foregroundColor(theme.text)
                    Text("🔒 Só nomes, tamanhos e números vão para o Gemini. Nunca o conteúdo dos arquivos.")
                        .font(.mono(10)).foregroundColor(theme.dim)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundColor(theme.dim)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            if !ai.isReady {
                AIKeySetup(theme: theme)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(chat.turns.dropFirst()) { t in AIBubble(theme: theme, turn: t) }
                        if chat.isThinking { AIThinking(theme: theme) }
                        if let e = chat.error {
                            Label(e, systemImage: "exclamationmark.triangle.fill")
                                .font(.mono(12, .bold)).foregroundColor(theme.danger)
                            Button("Tentar de novo") { chat.analyze(title: title, prompt: prompt) }
                                .buttonStyle(NeonButtonStyle(color: theme.primary))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 10) {
                    TextField("Pergunte mais alguma coisa…", text: $followUp)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 14))
                        .onSubmit(sendFollowUp)
                    Button("Enviar", action: sendFollowUp)
                        .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: true))
                        .disabled(chat.isThinking || followUp.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(24)
        .frame(width: 640, height: 560)
        .background(theme.background)
        .preferredColorScheme(.dark)
        .onAppear { if ai.isReady && chat.turns.isEmpty { chat.analyze(title: title, prompt: prompt) } }
        .onChange(of: ai.hasKey) { has in if has && chat.turns.isEmpty { chat.analyze(title: title, prompt: prompt) } }
    }

    private func sendFollowUp() {
        let q = followUp
        followUp = ""
        // Mantém os dados da ferramenta na conversa.
        chat.send(q, context: prompt)
    }
}

// MARK: - Configuração da chave

struct AIKeySetup: View {
    let theme: Theme
    @ObservedObject private var ai = GeminiAI.shared
    @State private var keyText = ""
    @State private var testing = false
    @State private var result: (ok: Bool, message: String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if ai.hasKey {
                HStack(spacing: 10) {
                    Image(systemName: "key.fill").foregroundColor(theme.primary)
                    Text("Chave guardada no Keychain: \(ai.maskedKey)").font(.mono(12, .bold)).foregroundColor(theme.text)
                    Spacer()
                    Button("Testar") { runTest() }
                        .buttonStyle(NeonButtonStyle(color: theme.primary))
                        .disabled(testing)
                    Button("Trocar / apagar") { ai.removeKey(); result = nil }
                        .buttonStyle(NeonButtonStyle(color: theme.danger))
                }
                Toggle(isOn: $ai.enabled) {
                    Label("Usar a inteligência artificial nas ferramentas", systemImage: "sparkles")
                        .font(.mono(12)).foregroundColor(theme.text)
                }
                .toggleStyle(.switch)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    Text("1").font(.mono(20, .black)).foregroundColor(theme.background)
                        .frame(width: 34, height: 34).background(Circle().fill(theme.primary))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pegue sua chave grátis no Google AI Studio").font(.mono(13, .bold)).foregroundColor(theme.text)
                        Button {
                            if let url = URL(string: "https://aistudio.google.com/apikey") { NSWorkspace.shared.open(url) }
                        } label: { Label("Abrir o Google AI Studio", systemImage: "arrow.up.right.square") }
                        .buttonStyle(NeonButtonStyle(color: theme.accent))
                    }
                }
                HStack(alignment: .top, spacing: 12) {
                    Text("2").font(.mono(20, .black)).foregroundColor(theme.background)
                        .frame(width: 34, height: 34).background(Circle().fill(theme.primary))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cole a chave aqui e salve").font(.mono(13, .bold)).foregroundColor(theme.text)
                        HStack {
                            SecureField("AIza…", text: $keyText)
                                .textFieldStyle(.roundedBorder)
                                .font(.mono(13))
                                .frame(maxWidth: 360)
                                .onSubmit(save)
                            Button("Salvar", action: save)
                                .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: true))
                                .disabled(keyText.trimmingCharacters(in: .whitespaces).count < 20)
                        }
                    }
                }
                Text("A chave fica guardada no Keychain do Mac (o cofre de senhas). Ela nunca vai para o GitHub.")
                    .font(.mono(10)).foregroundColor(theme.dim)
            }
            if testing { AIThinking(theme: theme) }
            if let r = result {
                Label(r.message, systemImage: r.ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.mono(12, .bold))
                    .foregroundColor(r.ok ? theme.primary : theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func save() {
        ai.setKey(keyText)
        keyText = ""
        SoundFX.shared.play(.success)
        runTest()
    }

    private func runTest() {
        testing = true
        result = nil
        Task {
            result = await ai.test()
            testing = false
            SoundFX.shared.play(result?.ok == true ? .success : .error)
        }
    }
}
