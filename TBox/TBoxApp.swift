import SwiftUI
import AVFoundation
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        _ = DownloadManager.shared
        UNUserNotificationCenter.current().delegate = self
        BackgroundCheck.register()
        Task { @MainActor in LiveDownloads.shared.start() }
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        DownloadManager.shared.backgroundCompletion = completionHandler
    }

    // Con la app abierta se usa el aviso interno; esto cubre notificaciones que llegan justo al volver.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

@main
struct TBoxApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()
    @StateObject private var downloads = DownloadManager.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .environmentObject(downloads)
                .onOpenURL { url in state.handle(url: url) }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("support.completed") private var completedDownloads = 0
    @AppStorage("support.asked") private var supportAsked = false
    @AppStorage("share.asked") private var shareAsked = false
    @AppStorage("welcome.seen") private var welcomeSeen = ""
    /// Se fija al abrir: si ya vio una bienvenida anterior, solo ve las novedades.
    @State private var welcomeIsUpdate = !(UserDefaults.standard.string(forKey: "welcome.seen") ?? "").isEmpty
    /// Descargas completadas al abrir la app: las tarjetas solo aparecen después de terminar una descarga
    /// en esta sesión, nunca al abrir (ni encima de la bienvenida).
    @State private var completedAtLaunch = UserDefaults.standard.integer(forKey: "support.completed")
    private var cardsAllowed: Bool {
        welcomeSeen == WelcomeView.edition && !state.showAdd && completedDownloads > completedAtLaunch
    }
    @ObservedObject private var updates = UpdateChecker.shared
    @State private var tab = RootView.initialTab

    /// La pestaña con la que abre la app (en modo demostración, la que pida la captura).
    private static var initialTab: Int {
        #if DEBUG
        if Demo.isOn { return Demo.tab }
        #endif
        return 0
    }

    var body: some View {
        Group {
            if state.isLoggedIn {
                #if DEBUG
                if let ref = Demo.detailRef {
                    NavigationStack { TorrentDetailView(ref: ref) }
                } else {
                    tabs
                }
                #else
                tabs
                #endif
            } else {
                LoginView()
            }
        }
        .overlay(alignment: .top) { ToastView().animation(.spring, value: Toaster.shared.current) }
        .fullScreenCover(isPresented: Binding(get: { welcomeSeen != WelcomeView.edition },
                                              set: { if !$0 { welcomeSeen = WelcomeView.edition } })) {
            WelcomeView(whatsNew: welcomeIsUpdate) { welcomeSeen = WelcomeView.edition }
        }
        .tint(Brand.accent)
        .onReceive(NotificationCenter.default.publisher(for: ClipboardRequest.name)) { _ in
            // iOS solo deja leer el portapapeles con la app a la vista; si aún no lo está, se atiende al activarse.
            if scenePhase == .active { addFromClipboardIfAsked() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { addFromClipboardIfAsked() }
            if phase == .active, state.isLoggedIn {
                Task { await state.refresh() }
                state.startPolling()
            } else if phase == .background {
                state.stopPolling()
                if state.isLoggedIn { BackgroundCheck.schedule() }
            }
        }
    }

    /// Las tres pestañas de la app, con sus hojas.
    private var tabs: some View {
        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Biblioteca", systemImage: "books.vertical") }
                .tag(0)
            DownloadsView()
                .withActivityBar()
                .tabItem { Label("En el iPhone", systemImage: "arrow.down.circle") }
                .tag(1)
            SettingsView()
                .tabItem { Label("Cuenta", systemImage: "person.crop.circle") }
                .badge(updates.updateAvailable ? 1 : 0)
                .tag(2)
        }
        .task {
            await updates.check()
            #if DEBUG
            if Demo.isOn, Demo.screen == "downloads" { DownloadManager.shared.loadDemo() }
            #endif
        }
        .sheet(isPresented: $state.showAdd) {
            AddView(initialText: state.incomingText, initialFile: state.incomingTorrentFile)
        }
        // Una tarjeta a la vez: compartir tras la 3.ª descarga, apoyar tras la 10.ª.
        .sheet(isPresented: Binding(get: { cardsAllowed && completedDownloads >= 3 && !shareAsked },
                                    set: { if !$0 { shareAsked = true } })) {
            ShareCard { shareAsked = true }
                .presentationDetents([.height(380)])
        }
        .sheet(isPresented: Binding(get: { cardsAllowed && completedDownloads >= 10 && shareAsked && !supportAsked },
                                    set: { if !$0 { supportAsked = true } })) {
            SupportCard { supportAsked = true }
                .presentationDetents([.height(330)])
        }
    }

    /// El botón del Centro de Control (o el atajo) pidió abrir Agregar con lo que hay copiado.
    private func addFromClipboardIfAsked() {
        guard state.isLoggedIn, ClipboardRequest.take() else { return }
        state.openAdd(text: UIPasteboard.general.string)
    }
}
