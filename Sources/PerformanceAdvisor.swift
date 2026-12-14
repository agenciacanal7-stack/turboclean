import SwiftUI
import AppKit

/// Uma sugestão curta e acionável de performance gerada automaticamente pelo sistema + IA Gemini.
struct PerfSuggestion: Identifiable, Equatable {
    enum Severity: String {
        case good, tip, warning
    }

    let id = UUID()
    let title: String
    let detail: String
    let actionLabel: String
    let symbol: String
    let severity: Severity
    let targetSection: AppSection?
    let triggerTurbo: Bool
    let fromAI: Bool

    func color(in theme: Theme) -> Color {
        switch severity {
        case .good: return theme.secondary
        case .tip: return theme.primary
        case .warning: return theme.danger
        }
    }
}

/// Observador automático de performance: lê o estado real do Mac e consulta o Gemini
/// em segundo plano para sugerir melhorias sem o Micael precisar perguntar nada.
@MainActor
final class PerformanceAdvisor: ObservableObject {
    @Published private(set) var suggestions: [PerfSuggestion] = []
    @Published private(set) var isObservingAI = false
    @Published private(set) var lastObservedAt: Date?
    @Published private(set) var usedGemini = false

    private var lastAICall: Date?
    private var timer: Timer?
    private weak var app: AppState?
    private weak var cleaner: CleanerStore?
    private weak var monitor: MonitorStore?
    private weak var startup: StartupStore?

    func attach(app: AppState, cleaner: CleanerStore, monitor: MonitorStore, startup: StartupStore) {
        self.app = app
        self.cleaner = cleaner
        self.monitor = monitor
        self.startup = startup

        // Primeira leitura rápida assim que o app abre.
        observe(forceAI: false)

        // Observa em segundo plano a cada 3 minutos.
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.observe(forceAI: false) }
        }
    }

    func observe(forceAI: Bool) {
        guard let app, let cleaner, let monitor else { return }

        // 1. Sempre entrega leitura local instantânea para a tela nunca ficar vazia.
        let local = buildLocalSuggestions(app: app, cleaner: cleaner, monitor: monitor, startup: startup)
        if suggestions.isEmpty || !usedGemini || forceAI {
            suggestions = local
        }
        lastObservedAt = Date()

        // 2. Se o Gemini estiver ativo e respeitando o intervalo mínimo, pede leitura inteligente.
        guard GeminiAI.shared.isReady else {
            usedGemini = false
            return
        }
        if !forceAI, let last = lastAICall, Date().timeIntervalSince(last) < 180 {
            return
        }
        guard !isObservingAI else { return }

        lastAICall = Date()
        isObservingAI = true

        let snapshot = buildSnapshot(app: app, cleaner: cleaner, monitor: monitor, startup: startup)
        Task {
            defer { isObservingAI = false }
            if let aiSuggestions = await fetchAISuggestions(snapshot: snapshot), !aiSuggestions.isEmpty {
                suggestions = Array(aiSuggestions.prefix(3))
                usedGemini = true
                lastObservedAt = Date()
            } else {
                suggestions = local
                usedGemini = false
            }
        }
    }

    private func buildLocalSuggestions(app: AppState, cleaner: CleanerStore, monitor: MonitorStore, startup: StartupStore?) -> [PerfSuggestion] {
        var list: [PerfSuggestion] = []

        if let root = app.volumes.first(where: { $0.isRoot }) {
            let pctFree = Int((root.freeFraction * 100).rounded())
            if root.freeFraction < 0.15 {
                list.append(PerfSuggestion(
                    title: "Disco com só \(formatBytes(root.free)) livres",
                    detail: "Abaixo de 15% livre o Mac fica lento. Limpe caches seguros agora.",
                    actionLabel: "Limpar agora",
                    symbol: "externaldrive.badge.exclamationmark",
                    severity: .warning,
                    targetSection: .clean,
                    triggerTurbo: false,
                    fromAI: false
                ))
            } else if cleaner.totalSize > 1_000_000_000 {
                list.append(PerfSuggestion(
                    title: "\(formatBytes(cleaner.totalSize)) prontos para limpar",
                    detail: "Caches e temporários acumulados que podem sair com segurança.",
                    actionLabel: "Revisar limpeza",
                    symbol: "sparkles",
                    severity: .tip,
                    targetSection: .clean,
                    triggerTurbo: false,
                    fromAI: false
                ))
            } else if pctFree < 30 {
                list.append(PerfSuggestion(
                    title: "Disco em \(100 - pctFree)% de uso",
                    detail: "Vale revisar arquivos grandes e duplicados para ganhar folga.",
                    actionLabel: "Ver pesados",
                    symbol: "doc.on.doc.fill",
                    severity: .tip,
                    targetSection: .large,
                    triggerTurbo: false,
                    fromAI: false
                ))
            }
        }

        if let heavy = monitor.apps.first(where: { $0.memory > 2_000_000_000 || $0.cpu > 60 }) {
            let memText = formatBytes(heavy.memory)
            list.append(PerfSuggestion(
                title: "\(heavy.name) pesando (\(memText))",
                detail: "Fechar apps pesados libera memória imediata para o Mac.",
                actionLabel: "Abrir Desempenho",
                symbol: "gauge.with.dots.needle.67percent",
                severity: heavy.memory > 4_000_000_000 || heavy.cpu > 80 ? .warning : .tip,
                targetSection: .monitor,
                triggerTurbo: false,
                fromAI: false
            ))
        } else if monitor.memoryFraction > 0.78 {
            list.append(PerfSuggestion(
                title: "Memória RAM em \(Int((monitor.memoryFraction * 100).rounded()))%",
                detail: "Use o Turbo para fechar apps pesados e limpar caches rápidos.",
                actionLabel: "Ativar Turbo",
                symbol: "bolt.fill",
                severity: .warning,
                targetSection: nil,
                triggerTurbo: true,
                fromAI: false
            ))
        }

        if let s = startup, s.items.filter({ $0.enabled }).count >= 6 {
            let count = s.items.filter { $0.enabled }.count
            list.append(PerfSuggestion(
                title: "\(count) apps ligam com o Mac",
                detail: "Desligar o que você não usa deixa o Mac mais leve desde o início.",
                actionLabel: "Ver Manutenção",
                symbol: "power",
                severity: .tip,
                targetSection: .maintenance,
                triggerTurbo: false,
                fromAI: false
            ))
        }

        if list.isEmpty {
            list.append(PerfSuggestion(
                title: "Mac leve e sob controle",
                detail: "Rode uma limpeza rápida ou organize suas pastas quando quiser.",
                actionLabel: "Ativar Turbo",
                symbol: "checkmark.seal.fill",
                severity: .good,
                targetSection: nil,
                triggerTurbo: true,
                fromAI: false
            ))
        }

        return Array(list.prefix(3))
    }

    private func buildSnapshot(app: AppState, cleaner: CleanerStore, monitor: MonitorStore, startup: StartupStore?) -> String {
        var lines: [String] = []
        lines.append(MacContext.summary(app: app, cleaner: cleaner, monitor: monitor))
        if let s = startup, !s.items.isEmpty {
            let enabled = s.items.filter { $0.enabled }
            lines.append("Itens ligando com o Mac: \(enabled.count) ativos (\(enabled.prefix(6).map { $0.name }.joined(separator: ", "))).")
        }
        return lines.joined(separator: "\n")
    }

    private struct RawAISuggestion: Decodable {
        let title: String
        let detail: String
        let action: String   // "clean" | "turbo" | "large" | "monitor" | "maintenance" | "organizer"
        let severity: String // "good" | "tip" | "warning"
    }

    private func fetchAISuggestions(snapshot: String) async -> [PerfSuggestion]? {
        let system = """
        Você é o motor de observação automática do TurboClean no Mac do Micael (que tem TDAH e prefere textos curtos e diretos).
        Analise os dados reais do Mac e devolva EXATAMENTE um JSON array com 2 a 3 sugestões práticas de performance.
        Regras rígidas:
        - Responda SOMENTE o JSON puro (sem crases, sem markdown, sem texto antes ou depois).
        - Cada item: {"title": "até 36 caracteres", "detail": "1 frase curta de até 75 caracteres", "action": "clean|turbo|large|monitor|maintenance|organizer", "severity": "good|tip|warning"}
        - Use os números reais dos dados. Nunca invente arquivos ou números.
        """
        let prompt = "Dados atuais do Mac:\n\(snapshot)\n\nDevolva o JSON array com as 2 a 3 melhores sugestões de performance agora:"
        guard let reply = try? await GeminiAI.shared.ask(prompt, history: [], system: system) else {
            return nil
        }
        let cleaned = extractJSONArray(from: reply)
        guard let data = cleaned.data(using: .utf8),
              let raw = try? JSONDecoder().decode([RawAISuggestion].self, from: data) else {
            return nil
        }
        return raw.map { item in
            let sev = PerfSuggestion.Severity(rawValue: item.severity.lowercased()) ?? .tip
            let mapped = mapAction(item.action.lowercased())
            return PerfSuggestion(
                title: item.title,
                detail: item.detail,
                actionLabel: mapped.label,
                symbol: mapped.symbol,
                severity: sev,
                targetSection: mapped.section,
                triggerTurbo: mapped.turbo,
                fromAI: true
            )
        }
    }

    private func extractJSONArray(from text: String) -> String {
        guard let start = text.firstIndex(of: "["),
              let end = text.lastIndex(of: "]"),
              start <= end else { return text }
        return String(text[start...end])
    }

    private func mapAction(_ action: String) -> (label: String, symbol: String, section: AppSection?, turbo: Bool) {
        switch action {
        case "clean": return ("Ir para Limpeza", "sparkles", .clean, false)
        case "turbo": return ("Ativar Turbo", "bolt.fill", nil, true)
        case "large": return ("Ver Pesados", "doc.on.doc.fill", .large, false)
        case "monitor": return ("Ver Desempenho", "gauge.with.dots.needle.67percent", .monitor, false)
        case "maintenance": return ("Abrir Manutenção", "wrench.and.screwdriver.fill", .maintenance, false)
        case "organizer": return ("Organizar", "folder.badge.gearshape", .organizer, false)
        default: return ("Ver Limpeza", "sparkles", .clean, false)
        }
    }
}

/// Bloco visual das sugestões automáticas de performance (cards em grade, estilo Arcade Vintage).
struct AISuggestionsStrip: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var advisor: PerformanceAdvisor

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                PanelLED(color: advisor.usedGemini ? theme.accent : theme.primary, on: true)
                Text(advisor.usedGemini ? "Sugestões da IA" : "Radar de performance")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundColor(theme.dim)
                if advisor.usedGemini {
                    Text("Gemini Auto")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundColor(theme.background)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(theme.accent))
                }
                HelpButton(theme: theme, text: "O TurboClean observa seu Mac automaticamente (disco, memória e apps abertos) e sugere o que traz mais performance agora, sem você precisar perguntar nada.", compact: true)
                if advisor.isObservingAI {
                    ProgressView().scaleEffect(0.6).frame(width: 14, height: 14)
                }
                Rectangle().fill(theme.dim.opacity(0.2)).frame(height: 1)
                Button {
                    SoundFX.shared.play(.click)
                    advisor.observe(forceAI: true)
                } label: {
                    Label("Reanalisar", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                }
                .buttonStyle(.borderless)
                .foregroundColor(theme.primary)
                .disabled(advisor.isObservingAI)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14)], spacing: 14) {
                ForEach(advisor.suggestions) { item in
                    suggestionCard(item, theme: theme)
                }
            }
        }
    }

    private func suggestionCard(_ item: PerfSuggestion, theme: Theme) -> some View {
        let c = item.color(in: theme)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                CRTIcon(theme: theme, symbol: item.symbol, color: c, size: 42, lit: item.severity == .warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(theme.text)
                        .lineLimit(2)
                    Text(item.detail)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundColor(theme.dim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Spacer()
                Button(item.actionLabel) {
                    SoundFX.shared.play(.click)
                    if item.triggerTurbo {
                        withAnimation { app.showTurbo = true }
                    } else if let sec = item.targetSection {
                        app.section = sec
                        if sec == .clean && cleaner.results.isEmpty && !cleaner.isBusy {
                            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
                        }
                    }
                }
                .buttonStyle(NeonButtonStyle(color: c, prominent: item.severity == .warning))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vintagePanel(theme, color: c, lit: item.severity == .warning)
    }
}
