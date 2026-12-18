import SwiftUI

/// Central de Manutenção unificada (F6): agrupa Inicialização, Saúde do Disco, Mapa do Disco, Oficina e Modo Mac Novo
/// em abas limpas no estilo Arcade Vintage, sem poluir o menu lateral.
struct MaintenanceHubView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case startup, diskhealth, diskmap, workshop, macnovo
        var id: String { rawValue }
        var title: String {
            switch self {
            case .startup: return "Inicialização"
            case .diskhealth: return "Saúde do Disco"
            case .diskmap: return "Mapa do Disco"
            case .workshop: return "Oficina"
            case .macnovo: return "Modo Mac Novo"
            }
        }
        var symbol: String {
            switch self {
            case .startup: return "power"
            case .diskhealth: return "stethoscope"
            case .diskmap: return "chart.pie"
            case .workshop: return "wrench.and.screwdriver.fill"
            case .macnovo: return "wand.and.stars"
            }
        }
    }

    @EnvironmentObject var app: AppState
    @State private var tab: Tab = .startup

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
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .buttonStyle(NeonButtonStyle(color: theme.primary, prominent: tab == item))
                }
                Spacer()
            }
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 10)

            Divider().background(theme.primary.opacity(0.25))

            Group {
                switch tab {
                case .startup: StartupView()
                case .diskhealth: DiskHealthView()
                case .diskmap: DiskMapView()
                case .workshop: WorkshopView()
                case .macnovo: MacNovoView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
