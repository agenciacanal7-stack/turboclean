import SwiftUI
import AppKit

/// Resumo do Mac em texto (só números e nomes) para a IA entender a situação.
enum MacContext {
    @MainActor
    static func summary(app: AppState, cleaner: CleanerStore, monitor: MonitorStore?) -> String {
        var lines: [String] = []
        lines.append("Computador: Mac Mini M1, macOS \(ProcessInfo.processInfo.operatingSystemVersionString), memória RAM \(formatBytes(Int64(ProcessInfo.processInfo.physicalMemory))).")
        for v in app.volumes {
            lines.append("Disco \(v.name)\(v.isRoot ? " (sistema)" : v.isInternal ? "" : " (externo)"): \(formatBytes(v.free)) livres de \(formatBytes(v.total)) (\(Int((v.freeFraction * 100).rounded()))% livre).")
        }
        if !cleaner.results.isEmpty {
            lines.append("Última análise de lixo: \(formatBytes(cleaner.totalSize)) no total.")
            for r in cleaner.results.sorted(by: { $0.totalSize > $1.totalSize }).prefix(10) where r.totalSize > 0 {
                lines.append("- \(r.definition.title): \(formatBytes(r.totalSize))\(r.definition.personal ? " (pessoal)" : "")")
            }
        } else {
            lines.append("Ainda não foi feita análise de lixo nesta sessão.")
        }
        if let m = monitor, !m.apps.isEmpty {
            lines.append("Processador em uso: \(Int(m.cpu))%. Memória usada: \(formatBytes(m.memoryUsed)) de \(formatBytes(m.memoryTotal)).")
            lines.append("Apps que mais usam memória agora:")
            for a in m.apps.sorted(by: { $0.memory > $1.memory }).prefix(8) {
                lines.append("- \(a.name): \(formatBytes(a.memory)), CPU \(Int(a.cpu))%")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Tela do Robô IA

struct AssistantView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var monitor: MonitorStore
    @StateObject private var chat = AIChat()
    @ObservedObject private var ai = GeminiAI.shared
    @State private var input = ""
    @State private var includeMac = true
    @AppStorage("aiSpeak") private var speak = false

    private let quick: [(String, String)] = [
        ("tortoise.fill", "Por que meu Mac está lento?"),
        ("externaldrive.fill", "Como liberar espaço rápido?"),
        ("checkmark.shield.fill", "O que posso apagar sem medo?"),
        ("folder.fill", "Me ajude a organizar meus arquivos"),
        ("calendar", "Monte um plano de manutenção semanal bem simples"),
        ("questionmark.bubble.fill", "O que é cache e por que ele cresce?"),
    ]

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                ScreenHeader(theme: theme, title: "Robô IA", subtitle: "Pergunte qualquer coisa sobre o seu Mac", symbol: "brain.head.profile")
                HelpButton(theme: theme, text: "O robô usa o Gemini, a inteligência artificial do Google, com a sua chave.\nCom “Usar dados do Mac” ligado, ele recebe só números: espaço livre, tamanho do lixo e os apps que mais usam memória. Nunca o conteúdo dos seus arquivos.\nAs respostas são curtas e em passos. Clique em Ouvir para escutar.")
                if !chat.turns.isEmpty {
                    Button { chat.reset() } label: { Label("Nova conversa", systemImage: "plus.bubble.fill") }
                        .buttonStyle(NeonButtonStyle(color: theme.dim))
                }
            }

            if !ai.isReady {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 16) {
                        RobotSprite(theme: theme, mood: .idle, size: 90).frame(width: 90, height: 90)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Falta só ligar o meu cérebro!").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundColor(theme.text)
                            Text("São 2 passos e leva 1 minuto. A chave é grátis.").font(.system(size: 14, design: .rounded)).foregroundColor(theme.dim)
                        }
                    }
                    AIKeySetup(theme: theme)
                }
                .padding(22)
                .vintagePanel(theme, color: theme.accent, lit: true)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if chat.turns.isEmpty {
                                emptyState(theme)
                            }
                            ForEach(chat.turns) { t in
                                AIBubble(theme: theme, turn: t).id(t.id)
                            }
                            if chat.isThinking { AIThinking(theme: theme).id("thinking") }
                            if let e = chat.error {
                                Label(e, systemImage: "exclamationmark.triangle.fill")
                                    .font(.mono(12, .bold)).foregroundColor(theme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                    }
                    .onChange(of: chat.turns.count) { _ in
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                }
                inputBar(theme)
            }
        }
        .padding(26)
        .frame(maxWidth: 1100)
        .frame(maxWidth: .infinity)
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
        .onChange(of: speak) { v in chat.speakAnswers = v }
        .onAppear { chat.speakAnswers = speak }
    }

    private func emptyState(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                RobotSprite(theme: theme, mood: .happy, size: 96).frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Oi, Micael! Em que posso ajudar?").font(.system(size: 24, weight: .heavy, design: .rounded)).foregroundColor(theme.text)
                    Text("Toque numa pergunta ou escreva a sua.").font(.system(size: 14, design: .rounded)).foregroundColor(theme.dim)
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                ForEach(quick, id: \.1) { q in
                    Button {
                        send(q.1)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: q.0).font(.system(size: 24, weight: .bold)).foregroundColor(theme.accent)
                                .frame(width: 34)
                            Text(q.1).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundColor(theme.text)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .vintagePanel(theme, color: theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func inputBar(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TextField("Escreva sua pergunta…", text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, design: .rounded))
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.accent.opacity(0.6), lineWidth: 1))
                    .onSubmit { send(input) }
                Button {
                    send(input)
                } label: {
                    Image(systemName: "paperplane.fill").font(.system(size: 18, weight: .bold))
                }
                .buttonStyle(NeonButtonStyle(color: theme.accent, prominent: true, big: true))
                .disabled(chat.isThinking || input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack(spacing: 18) {
                Toggle(isOn: $includeMac) {
                    Label("Usar dados do Mac", systemImage: "cpu").font(.mono(11)).foregroundColor(theme.text)
                }
                Toggle(isOn: $speak) {
                    Label("Ler as respostas em voz alta", systemImage: "speaker.wave.2.fill").font(.mono(11)).foregroundColor(theme.text)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private func send(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        input = ""
        chat.send(q, context: includeMac ? MacContext.summary(app: app, cleaner: cleaner, monitor: monitor) : nil)
    }
}

// MARK: - Perguntas que cada ferramenta manda para a IA

@MainActor
enum AIPrompts {
    private static func home(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    static func clean(_ cleaner: CleanerStore) -> String {
        var l = ["Fiz uma análise de lixo no Mac. Estas são as categorias encontradas (nome, tamanho, tipo):"]
        for r in cleaner.results.sorted(by: { $0.totalSize > $1.totalSize }) where r.totalSize > 0 {
            let kind = r.definition.group == .safe ? "lixo seguro" : "revisar"
            let marked = r.items.contains { cleaner.selected.contains($0.id) } ? "marcado" : "não marcado"
            l.append("- \(r.definition.title): \(formatBytes(r.totalSize)), \(r.items.count) itens, \(kind)\(r.definition.personal ? ", pessoal" : ""), \(marked). \(r.definition.detail.prefix(140))")
        }
        l.append("\nMe diga em poucos passos: o que posso limpar sem medo (✅), o que devo revisar (⚠️) e o que é melhor deixar (⛔). Termine com a ordem que você faria.")
        return l.joined(separator: "\n")
    }

    static func large(_ store: LargeFilesStore) -> String {
        var l: [String] = []
        if store.mode == .large {
            l.append("Estes são os maiores arquivos que achei em \(home(store.folder.path)) (caminho, tamanho, última modificação):")
            for f in store.largeFiles.prefix(40) {
                l.append("- \(home(f.url.path)): \(formatBytes(f.size)), \(formatDate(f.modified))")
            }
        } else {
            l.append("Estes são grupos de arquivos duplicados (cópias iguais) em \(home(store.folder.path)):")
            for g in store.groups.prefix(25) {
                l.append("- \(g.files.count) cópias, \(formatBytes(g.wasted)) desperdiçados: " + g.files.prefix(4).map { home($0.url.path) }.joined(separator: " | "))
            }
        }
        l.append("\nPelo nome, tipo e data, diga o que parece seguro apagar (✅), o que revisar (⚠️) e o que manter (⛔). Nos duplicados, diga qual cópia manter. Seja breve.")
        return l.joined(separator: "\n")
    }

    static func apps(_ store: UninstallerStore) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = "MMM/yyyy"
        var l = ["Estes são os apps instalados no Mac (nome, tamanho, último uso):"]
        for a in store.apps.sorted(by: { $0.size > $1.size }).prefix(60) {
            l.append("- \(a.name) (\(a.bundleID)): \(formatBytes(a.size)), \(a.lastUsed.map { "usado em \(f.string(from: $0))" } ?? "sem registro de uso")")
        }
        l.append("\nQuais parecem esquecidos ou pesados e poderiam sair (✅), quais revisar (⚠️) e quais são do sistema ou importantes (⛔)? Máximo 8 sugestões.")
        return l.joined(separator: "\n")
    }

    static func startup(_ store: StartupStore) -> String {
        var l = ["Estes itens ligam junto com o Mac (nome, detalhe, tipo, ligado?):"]
        for i in store.items.prefix(60) {
            l.append("- \(i.name) — \(i.detail) — \(i.kindLabel) — \(i.enabled ? "ligado" : "desligado")")
        }
        l.append("\nExplique em uma linha o que cada item importante faz e diga quais posso desligar sem problema (✅), quais deixar (⛔) e quais revisar (⚠️). Agrupe e seja breve.")
        return l.joined(separator: "\n")
    }

    static func performance(_ store: MonitorStore, app: AppState) -> String {
        var l = ["Situação do Mac Mini M1 agora:"]
        l.append("Processador: \(Int(store.cpu))% em uso. Memória: \(formatBytes(store.memoryUsed)) de \(formatBytes(store.memoryTotal)).")
        if let v = app.volumes.first(where: { $0.isRoot }) {
            l.append("Disco do sistema: \(formatBytes(v.free)) livres de \(formatBytes(v.total)).")
        }
        l.append("Apps que mais pesam:")
        for a in store.apps.sorted(by: { $0.memory > $1.memory }).prefix(12) {
            l.append("- \(a.name): \(formatBytes(a.memory)) de memória, CPU \(Int(a.cpu))%")
        }
        l.append("\nO Mac está lento? Diga a causa mais provável e 3 a 5 passos simples para resolver, usando as ferramentas do TurboClean quando der.")
        return l.joined(separator: "\n")
    }
}
