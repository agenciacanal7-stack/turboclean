import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct OrganizerView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case organize, search
        var id: String { rawValue }
        var title: String { self == .organize ? "Organizar Pastas" : "Busca IA (Conteúdo)" }
        var symbol: String { self == .organize ? "folder.badge.gearshape" : "text.viewfinder" }
    }

    @EnvironmentObject var app: AppState
    @EnvironmentObject var organizer: OrganizerStore
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var background: BackgroundService
    @State private var tab: Tab = .organize
    @State private var isTargeted = false
    @State private var showRules = false
    @State private var showConfirm = false
    @State private var expanded: Set<String> = []

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ForEach(Tab.allCases) { item in
                    Button {
                        SoundFX.shared.play(.click)
                        tab = item
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.mono(12, .bold))
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: tab == item))
                }
                Spacer()
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 10)

            Divider().background(theme.primary.opacity(0.25))

            if tab == .search {
                ContentSearchView()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ScreenHeader(theme: theme, title: "Organizador", subtitle: "Arruma uma pasta bagunçada em subpastas. Nunca apaga nada.", symbol: "folder.badge.gearshape")

                    dropZone(theme)

                    // Modo
                    HStack(spacing: 12) {
                        ForEach(OrganizeMode.allCases) { mode in
                            let selected = organizer.mode == mode
                            Button {
                                organizer.mode = mode
                                organizer.buildPlan()
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Image(systemName: mode.symbol)
                                        .font(.system(size: 20, weight: .semibold))
                                    Text(mode.title)
                                        .font(.mono(13, .bold))
                                    Text(mode.detail)
                                        .font(.mono(9))
                                        .foregroundColor(selected ? theme.background.opacity(0.8) : theme.dim)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .foregroundColor(selected ? theme.background : theme.text)
                                .background(RoundedRectangle(cornerRadius: 10).fill(selected ? theme.primary : theme.panel))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.primary.opacity(selected ? 1 : 0.4), lineWidth: 1))
                                .shadow(color: selected ? theme.primary.opacity(0.7) : .clear, radius: 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if organizer.isPlanning {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            RobotSprite(theme: theme, mood: .eating, size: 34)
                            Text("A IA está olhando dentro das fotos e PDFs…").font(.mono(11, .bold)).foregroundColor(theme.primary)
                        }
                    }

                    if organizer.mode == .subject {
                        HStack(spacing: 12) {
                            Button {
                                showRules = true
                            } label: {
                                Label("Editar regras (\(organizer.rules.count))", systemImage: "list.bullet.rectangle")
                            }
                            .buttonStyle(NeonButtonStyle(color: theme.accent))
                            Toggle(isOn: Binding(
                                get: { organizer.unmatchedToOthers },
                                set: { organizer.unmatchedToOthers = $0; organizer.buildPlan() }
                            )) {
                                Text("Arquivos sem regra vão para “Outros”")
                                    .font(.mono(11))
                                    .foregroundColor(theme.text)
                            }
                            .toggleStyle(.switch)
                            Spacer()
                        }
                    }

                    if let error = organizer.errorMessage {
                        banner(theme, text: error, symbol: "exclamationmark.triangle.fill", color: theme.danger)
                    }
                    if let msg = organizer.message {
                        banner(theme, text: msg, symbol: "checkmark.seal.fill", color: theme.primary)
                    }

                    if organizer.folder != nil {
                        preview(theme)
                    }

                    autoSection(theme)
                }
                .padding(26)
            }
                if organizer.folder != nil {
                    footer(theme)
                }
            }
        }
        .sheet(isPresented: $showRules) {
            RulesEditor()
                .environmentObject(app)
                .environmentObject(organizer)
        }
        .alert("Organizar a pasta?", isPresented: $showConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Organizar") {
                organizer.apply(history: history, protected: app.protectedFolders)
                SoundFX.shared.play(.success)
            }
        } message: {
            Text("\(organizer.activeMoves.count) arquivos serão movidos para \(Set(organizer.activeMoves.map { $0.destination }).count) pastas dentro de “\(organizer.folder?.lastPathComponent ?? "")”. Nada é apagado, e dá para desfazer no Histórico.")
        }
    }

    // MARK: - Área de soltar

    private func dropZone(_ theme: Theme) -> some View {
        HStack(spacing: 16) {
            Image(systemName: organizer.folder == nil ? "tray.and.arrow.down.fill" : "folder.fill")
                .font(.system(size: 34))
                .foregroundColor(theme.primary)
                .neonGlow(theme.primary)
            VStack(alignment: .leading, spacing: 4) {
                Text(organizer.folder?.lastPathComponent ?? "Arraste uma pasta para cá")
                    .font(.mono(16, .bold))
                    .foregroundColor(theme.text)
                Text(organizer.folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "ou escolha uma pasta, como Downloads ou Mesa")
                    .font(.mono(10))
                    .foregroundColor(theme.dim)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Menu {
                quickFolder("Downloads")
                quickFolder("Desktop", label: "Mesa")
                quickFolder("Documents", label: "Documentos")
            } label: {
                Text("Atalhos")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button {
                let home = FileManager.default.homeDirectoryForCurrentUser
                if let url = app.chooseFolder(message: "Escolha a pasta para organizar", startAt: home.appendingPathComponent("Downloads")) {
                    organizer.setFolder(url, protected: app.protectedFolders)
                }
            } label: {
                Label("Escolher pasta", systemImage: "folder")
            }
            .buttonStyle(NeonButtonStyle(color: theme.primary))
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isTargeted ? theme.primary.opacity(0.15) : theme.panel.opacity(0.9))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(theme.primary.opacity(isTargeted ? 1 : 0.6), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $isTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url = url else { return }
                DispatchQueue.main.async {
                    organizer.setFolder(url, protected: app.protectedFolders)
                }
            }
            return true
        }
    }

    private func quickFolder(_ name: String, label: String? = nil) -> some View {
        Button(label ?? name) {
            let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(name, isDirectory: true)
            organizer.setFolder(url, protected: app.protectedFolders)
        }
    }

    // MARK: - Prévia

    private func preview(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("COMO VAI FICAR")
                    .font(.mono(12, .bold))
                    .foregroundColor(theme.dim)
                Spacer()
                Button {
                    organizer.buildPlan()
                } label: {
                    Label("Ler de novo", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .foregroundColor(theme.primary)
            }
            if organizer.plan.isEmpty {
                Text(organizer.mode == .subject
                     ? "Nenhum arquivo combina com as regras. Edite as regras ou ligue “Outros”."
                     : "Nenhum arquivo solto nesta pasta. Ela já está organizada!")
                    .font(.mono(12))
                    .foregroundColor(theme.text)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .neonPanel(theme, glow: false)
            }
            ForEach(organizer.groupedPlan, id: \.destination) { group in
                let isOpen = expanded.contains(group.destination)
                VStack(alignment: .leading, spacing: 4) {
                    Button {
                        if isOpen { expanded.remove(group.destination) } else { expanded.insert(group.destination) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill")
                                .foregroundColor(theme.secondary)
                            Text(group.destination.replacingOccurrences(of: "/", with: "  ›  "))
                                .font(.mono(13, .bold))
                                .foregroundColor(theme.text)
                            Spacer()
                            Text("\(group.moves.count) arquivos  •  \(formatBytes(group.moves.reduce(0) { $0 + $1.size }))")
                                .font(.mono(11))
                                .foregroundColor(theme.dim)
                            Image(systemName: "chevron.right")
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                .foregroundColor(theme.dim)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if isOpen {
                        ForEach(group.moves) { move in
                            HStack(spacing: 8) {
                                NeonCheckBox(theme: theme, state: organizer.excluded.contains(move.id) ? .off : .on) {
                                    if organizer.excluded.contains(move.id) { organizer.excluded.remove(move.id) } else { organizer.excluded.insert(move.id) }
                                }
                                Text(move.source.lastPathComponent)
                                    .font(.mono(11))
                                    .foregroundColor(theme.text)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(formatBytes(move.size))
                                    .font(.mono(10))
                                    .foregroundColor(theme.dim)
                            }
                            .padding(.leading, 26)
                        }
                    }
                }
                .padding(12)
                .neonPanel(theme, color: theme.secondary, glow: false)
            }
        }
    }

    // MARK: - Organização automática

    private func autoSection(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 22))
                    .foregroundColor(theme.secondary)
                    .neonGlow(theme.secondary, radius: 5)
                Text("ORGANIZAÇÃO AUTOMÁTICA")
                    .font(.mono(13, .black))
                    .foregroundColor(theme.secondary)
                HelpButton(theme: theme, text: "Escolha pastas, SSDs ou HDs para o TurboClean vigiar. A cada 5 minutos, em segundo plano, ele arruma os arquivos soltos no primeiro nível da pasta (por tipo, data ou assunto). Ele não mexe dentro de subpastas que já existem, não apaga nada, e tudo pode ser desfeito no Histórico. Arquivos mexidos nos últimos 2 minutos esperam a próxima rodada.")
                Spacer()
                Menu {
                    Button("Escolher pasta…") {
                        if let url = app.chooseFolder(message: "Qual pasta o TurboClean deve manter organizada?") {
                            addWatched(url)
                        }
                    }
                    if let current = organizer.folder {
                        Button("Pasta atual: \(current.lastPathComponent)") { addWatched(current) }
                    }
                    Divider()
                    ForEach(app.volumes.filter { !$0.isRoot }) { v in
                        Button("Disco: \(v.name)") { addWatched(v.url) }
                    }
                    let home = FileManager.default.homeDirectoryForCurrentUser
                    Button("Downloads") { addWatched(home.appendingPathComponent("Downloads")) }
                    Button("Mesa") { addWatched(home.appendingPathComponent("Desktop")) }
                } label: {
                    Label("Vigiar pasta ou disco", systemImage: "plus.circle.fill")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if background.watched.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "eye.slash").foregroundColor(theme.dim)
                    Text("Nenhuma pasta vigiada").font(.mono(11)).foregroundColor(theme.dim)
                }
            }
            ForEach($background.watched) { $folder in
                HStack(spacing: 12) {
                    Image(systemName: folder.path.hasPrefix("/Volumes/") ? "externaldrive.fill" : "folder.fill")
                        .font(.system(size: 18))
                        .foregroundColor(folder.enabled ? theme.primary : theme.dim)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(folder.url.lastPathComponent).font(.mono(12, .bold)).foregroundColor(theme.text)
                        Text((folder.path as NSString).abbreviatingWithTildeInPath).font(.mono(9)).foregroundColor(theme.dim).lineLimit(1)
                    }
                    Spacer()
                    Picker("", selection: $folder.mode) {
                        ForEach(OrganizeMode.allCases) { m in
                            Label(m.title, systemImage: m.symbol).tag(m.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    Toggle("", isOn: $folder.enabled).toggleStyle(.switch).labelsHidden()
                    Button {
                        background.watched.removeAll { $0.id == folder.id }
                    } label: { Image(systemName: "minus.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundColor(theme.danger)
                }
                .padding(10)
                .neonPanel(theme, color: folder.enabled ? theme.primary : theme.dim, glow: false)
            }
            if !background.watched.isEmpty {
                Button {
                    SoundFX.shared.play(.whoosh)
                    background.organizeWatched()
                } label: { Label("Organizar agora", systemImage: "arrow.triangle.2.circlepath") }
                .buttonStyle(NeonButtonStyle(color: theme.secondary))
            }
        }
        .padding(16)
        .neonPanel(theme, color: theme.secondary, glow: false)
    }

    private func addWatched(_ url: URL) {
        if let problem = organizer.validate(url) {
            organizer.errorMessage = problem
            SoundFX.shared.play(.error)
            return
        }
        SoundFX.shared.play(.found)
        background.addWatched(url, mode: organizer.mode)
    }

    private func footer(_ theme: Theme) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("VAI MOVER")
                    .font(.mono(10, .bold))
                    .foregroundColor(theme.dim)
                Text("\(organizer.activeMoves.count) arquivos")
                    .font(.mono(17, .black))
                    .foregroundColor(theme.text)
            }
            Spacer()
            Button {
                showConfirm = true
            } label: {
                Label("Organizar agora", systemImage: "wand.and.stars")
                    .frame(minWidth: 170)
            }
            .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true, big: true))
            .disabled(organizer.activeMoves.isEmpty || organizer.isWorking)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .background(theme.panel.opacity(0.8))
        .overlay(Rectangle().fill(theme.primary.opacity(0.4)).frame(height: 1), alignment: .top)
    }

    private func banner(_ theme: Theme, text: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundColor(color)
            Text(text)
                .font(.mono(11))
                .foregroundColor(theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(12)
        .neonPanel(theme, color: color)
    }
}

// MARK: - Editor de regras por assunto

struct RulesEditor: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var organizer: OrganizerStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 14) {
            Text("REGRAS POR ASSUNTO")
                .font(.mono(18, .black))
                .foregroundColor(theme.primary)
            Text("Se o nome do arquivo tiver uma das palavras, ele vai para a pasta. A primeira regra que combinar vence. Ex.: palavras “boleto, fatura”, pasta “Financeiro”, só para “pdf”.")
                .font(.mono(10))
                .foregroundColor(theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("PALAVRAS").frame(maxWidth: .infinity, alignment: .leading)
                Text("PASTA").frame(width: 170, alignment: .leading)
                Text("SÓ EXTENSÕES").frame(width: 110, alignment: .leading)
                Text("ANO/MÊS").frame(width: 70)
                Spacer().frame(width: 26)
            }
            .font(.mono(9, .bold))
            .foregroundColor(theme.dim)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach($organizer.rules) { $rule in
                        HStack {
                            TextField("palavras, separadas, por vírgula", text: $rule.keywords)
                            TextField("Pasta", text: $rule.folder).frame(width: 170)
                            TextField("pdf, jpg", text: $rule.extensions).frame(width: 110)
                            Toggle("", isOn: $rule.byDate).labelsHidden().frame(width: 70)
                            Button {
                                organizer.rules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .foregroundColor(theme.danger)
                            .frame(width: 26)
                        }
                        .textFieldStyle(.roundedBorder)
                        .font(.mono(11))
                    }
                }
            }
            .frame(minHeight: 280)
            HStack {
                Button {
                    organizer.rules.append(SubjectRule(keywords: "", folder: "Nova pasta", byDate: false))
                } label: {
                    Label("Nova regra", systemImage: "plus")
                }
                .buttonStyle(NeonButtonStyle(color: theme.primary))
                Button("Restaurar padrão") { organizer.resetRules() }
                    .buttonStyle(NeonButtonStyle(color: theme.dim))
                Spacer()
                Button("Pronto") {
                    organizer.buildPlan()
                    dismiss()
                }
                .buttonStyle(NeonButtonStyle(color: theme.secondary, prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 760, height: 520)
        .background(theme.background)
        .preferredColorScheme(.dark)
    }
}
