import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }
}

@main
struct TurboCleanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var app = AppState()
    @StateObject private var cleaner = CleanerStore()
    @StateObject private var organizer = OrganizerStore()
    @StateObject private var large = LargeFilesStore()
    @StateObject private var history = HistoryStore()

    var body: some Scene {
        Window("TurboClean", id: "main") {
            RootView()
                .environmentObject(app)
                .environmentObject(cleaner)
                .environmentObject(organizer)
                .environmentObject(large)
                .environmentObject(history)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(app)
                .environmentObject(cleaner)
                .environmentObject(history)
        } label: {
            Image(systemName: "bolt.circle.fill")
        }
    }
}

/// Ícone na barra de cima do Mac: espaço livre e atalhos.
struct MenuBarContent: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var cleaner: CleanerStore
    @EnvironmentObject var history: HistoryStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(app.volumes) { volume in
            Text("\(volume.name): \(formatBytes(volume.free)) livres")
        }
        Divider()
        Button("Análise TURBO") {
            app.section = .clean
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
            cleaner.scan(volume: app.selectedVolume, protected: app.protectedFolders)
        }
        Button("Esvaziar Lixeira") {
            let alert = NSAlert()
            alert.messageText = "Esvaziar a Lixeira?"
            alert.informativeText = "Tudo o que está na Lixeira será apagado para sempre."
            alert.addButton(withTitle: "Esvaziar")
            alert.addButton(withTitle: "Cancelar")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                cleaner.emptyTrash(history: history)
            }
        }
        Button("Abrir TurboClean") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Atualizar espaço livre") { app.refreshVolumes() }
        Divider()
        Button("Sair do TurboClean") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
