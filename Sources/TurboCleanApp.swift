import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        SystemNotifier.shared.configure()
        DDCController.recoverIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        OFFTimeStore.shared.shutdownCleanup()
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
    @StateObject private var startup = StartupStore()
    @StateObject private var monitor = MonitorStore()
    @StateObject private var uninstaller = UninstallerStore()
    @StateObject private var similar = SimilarMediaStore()
    @StateObject private var diskHealth = DiskHealthStore()
    @StateObject private var background = BackgroundService()
    @StateObject private var achievements = AchievementStore()
    @StateObject private var menuGraph = MenuBarGraph()
    @StateObject private var mover = MoveStore()
    @StateObject private var crossDupes = CrossDupesStore()
    @StateObject private var advisor = PerformanceAdvisor()
    @StateObject private var contentSearch = ContentSearchStore()
    @StateObject private var diskMap = DiskMapStore()
    @StateObject private var offtime = OFFTimeStore.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("TurboClean", id: "main") {
            RootView()
                .environmentObject(app)
                .environmentObject(cleaner)
                .environmentObject(organizer)
                .environmentObject(large)
                .environmentObject(history)
                .environmentObject(startup)
                .environmentObject(monitor)
                .environmentObject(uninstaller)
                .environmentObject(similar)
                .environmentObject(diskHealth)
                .environmentObject(background)
                .environmentObject(achievements)
                .environmentObject(mover)
                .environmentObject(crossDupes)
                .environmentObject(advisor)
                .environmentObject(contentSearch)
                .environmentObject(diskMap)
                .environmentObject(offtime)
                .onAppear {
                    SystemNotifier.shared.app = app
                    SystemNotifier.shared.openMainWindow = { [openWindow] in
                        openWindow(id: "main")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    Watchdog.shared.start()
                    DiskForecast.shared.sample()
                    background.history = history
                    background.app = app
                    background.organizer = organizer
                    background.requestNotifications()
                    background.start()
                    achievements.attach(history)
                    ChiptunePlayer.shared.startIfEnabled()
                    UpdateManager.shared.start()
                    monitor.sampleOnce()
                    advisor.attach(app: app, cleaner: cleaner, monitor: monitor, startup: startup)
                    if UserDefaults.standard.bool(forKey: "justUpdated") {
                        UserDefaults.standard.set(false, forKey: "justUpdated")
                        SoundFX.shared.play(.success)
                        MascotVoice.shared.say("Upgrade concluído! Agora estou na versão \(UpdateManager.shared.currentVersion).")
                    }
                    // Teste automático da atualização (usado só no robô de testes): lê a última versão no GitHub e fecha.
                    if UserDefaults.standard.bool(forKey: "updateSelfTest") {
                        Task {
                            do {
                                let r = try await UpdateManager.fetchLatest()
                                print("UPDATE_SELFTEST_OK tag=\(r.tag) build=\(r.build) local=\(UpdateManager.shared.currentBuild) zip=\(r.zipURL != nil)")
                            } catch {
                                print("UPDATE_SELFTEST_FAIL \(error.localizedDescription)")
                            }
                            exit(0)
                        }
                    }
                    // Teste automático da voz (usado só no robô de testes): fala com os 3 efeitos e fecha.
                    if UserDefaults.standard.bool(forKey: "voiceSelfTest") {
                        let v = MascotVoice.shared
                        v.say("Teste natural.", force: true, voice: .dii, effect: .natural)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { v.say("Teste Jarvis.", force: true, voice: .miro, effect: .jarvis) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { v.say("Teste robô.", force: true, voice: .system, effect: .robot) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 14) {
                            print("VOICE_SELFTEST_OK")
                            exit(0)
                        }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MiniPanelView()
                .environmentObject(app)
                .environmentObject(cleaner)
                .environmentObject(history)
                .environmentObject(background)
                .environmentObject(offtime)
        } label: {
            Image(nsImage: menuGraph.image)
        }
        .menuBarExtraStyle(.window)
    }
}
