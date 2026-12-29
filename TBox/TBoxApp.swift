import SwiftUI
import AVFoundation
import Combine
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        _ = DownloadManager.shared
        UNUserNotificationCenter.current().delegate = self
        Notifier.registerCategories()
        BackgroundCheck.register()
        Task { @MainActor in LiveDownloads.shared.start() }
        SpotlightCleanup.run()
        QuickActions.install()
        IncomingFiles.purge()
        return true
    }

    /// La escena usa un delegado propio para recibir los accesos rápidos del ícono.
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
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

    /// Tocar un aviso de «Listo en TorBox» o uno de sus botones.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        guard let ref = ReadyAction.ref(from: response.notification.request.content.userInfo) else {
            completionHandler()
            return
        }
        if response.actionIdentifier == Notifier.downloadAction {
            Task {
                await ReadyAction.download(ref)
                completionHandler()
            }
        } else {
            Task { @MainActor in
                ReadyAction.open(ref)
                completionHandler()
            }
        }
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
    @AppStorage("support.askedEdition") private var supportAskedEdition = ""
    @AppStorage("support.askedAt") private var supportAskedAt = 0.0
    @AppStorage(SupportRule.tappedKey) private var supportTapped = false
    @AppStorage("share.asked") private var shareAsked = false
    @AppStorage("welcome.seen") private var welcomeSeen = ""
    @AppStorage("assistant.show") private var showAssistant = true
    /// Se fija al abrir: la última versión cuyas novedades vio, para mostrar las que le faltan.
    @State private var welcomeFrom = UserDefaults.standard.string(forKey: "welcome.seen") ?? ""
    /// Descargas completadas al abrir la app: las tarjetas solo aparecen después de terminar una descarga
    /// en esta sesión, nunca al abrir (ni encima de la bienvenida).
    @State private var completedAtLaunch = UserDefaults.standard.integer(forKey: "support.completed")
    private var cardsAllowed: Bool {
        welcomeSeen == WelcomeView.edition && !state.showAdd && !showUpdate && completedDownloads > completedAtLaunch
    }
    private var supportDue: Bool {
        SupportRule.shouldAsk(completed: completedDownloads, tapped: supportTapped,
                              askedEdition: supportAskedEdition, edition: WelcomeView.majorEdition,
                              lastAsked: supportAskedAt > 0 ? Date(timeIntervalSince1970: supportAskedAt) : nil,
                              now: Date())
    }
    private func supportShown() {
        supportAskedEdition = WelcomeView.majorEdition
        supportAskedAt = Date().timeIntervalSince1970
    }
    @ObservedObject private var updates = UpdateChecker.shared
    @State private var tab = RootView.initialTab
    @AppStorage(UpdatePrompt.shownKey) private var updateShown = ""
    @State private var showUpdate = false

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
            WelcomeView(seen: welcomeFrom) { welcomeSeen = WelcomeView.edition }
        }
        .tint(Brand.accent)
        .onAppear {
            AppLock.shared.appActive()
            applyQuickAction()
            applyReadyAction()
        }
        .onReceive(NotificationCenter.default.publisher(for: QuickActions.didTrigger)) { _ in applyQuickAction() }
        .onReceive(NotificationCenter.default.publisher(for: ReadyAction.didOpen)) { _ in applyReadyAction() }
        .onChange(of: state.isLoggedIn) { _, _ in
            applyQuickAction()
            applyReadyAction()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: AppLock.shared.appActive()
            case .inactive: AppLock.shared.appInactive()
            case .background: AppLock.shared.appLeft()
            @unknown default: break
            }
            if phase == .active { CastManager.shared.resume(); CastManager.shared.restore() }
            if phase == .active, state.isLoggedIn {
                Task { await state.refresh() }
                state.startPolling()
            } else if phase == .background {
                state.stopPolling()
                if state.isLoggedIn { BackgroundCheck.schedule() }
                QuickActions.install()
            }
        }
    }

    /// Atiende el acceso rápido del ícono que esté pendiente. Sin sesión iniciada espera a que la haya.
    private func applyQuickAction() {
        guard state.isLoggedIn, let type = QuickActions.pending else { return }
        QuickActions.pending = nil
        switch type {
        case QuickActions.add: state.openAdd()
        case QuickActions.downloads: tab = 1
        case QuickActions.assistant: tab = showAssistant ? 3 : 0
        default: break
        }
    }

    /// Abre en la biblioteca la descarga del aviso que el usuario tocó.
    private func applyReadyAction() {
        guard state.isLoggedIn, let ref = ReadyAction.pending else { return }
        ReadyAction.pending = nil
        tab = 0
        state.pendingOpen = ref
    }

    /// Abre la ventana de actualización si hay una versión nueva que todavía no se le mostró.
    /// Solo al entrar a la app, y nunca encima de las novedades ni de algo que esté agregando.
    private func offerUpdate() {
        #if DEBUG
        if Demo.isOn, Demo.screen != "update" { return }
        #endif
        guard welcomeSeen == WelcomeView.edition, !state.showAdd else { return }
        showUpdate = UpdatePrompt.isDue(available: updates.updateAvailable, key: updates.promptKey, shown: updateShown)
    }

    /// Las pestañas de la app (el asistente se puede ocultar en Cuenta), con sus hojas.
    private var tabs: some View {
        TabView(selection: $tab) {
            LibraryView()
                .tabItem { Label("Biblioteca", systemImage: "books.vertical") }
                .tag(0)
            DownloadsView()
                .withActivityBar()
                .tabItem { Label("En el iPhone", systemImage: "arrow.down.circle") }
                .tag(1)
            if showAssistant {
                AssistantView()
                    .tabItem { Label("Asistente", systemImage: "sparkles") }
                    .tag(3)
            }
            SettingsView()
                .tabItem { Label("Cuenta", systemImage: "person.crop.circle") }
                .badge(updates.updateAvailable ? 1 : 0)
                .tag(2)
        }
        .task {
            await updates.check()
            offerUpdate()
            #if DEBUG
            if Demo.isOn, Demo.screen == "downloads" { DownloadManager.shared.loadDemo() }
            #endif
        }
        .sheet(isPresented: $showUpdate) {
            // Se anota al mostrarse: si algo la tapó, vuelve a salir la próxima vez que abra la app.
            UpdateView().onAppear { updateShown = updates.promptKey }
        }
        .sheet(isPresented: $state.showAdd) {
            AddView(initialText: state.incomingText, initialFiles: state.incomingTorrentFiles)
        }
        // Una tarjeta a la vez: compartir tras la 3.ª descarga, apoyar tras la 10.ª (una vez por versión grande).
        .sheet(isPresented: Binding(get: { cardsAllowed && completedDownloads >= 3 && !shareAsked },
                                    set: { if !$0 { shareAsked = true } })) {
            ShareCard { shareAsked = true }
                .presentationDetents([.height(380)])
        }
        .sheet(isPresented: Binding(get: { cardsAllowed && shareAsked && supportDue },
                                    set: { if !$0 { supportShown() } })) {
            SupportCard { supportShown() }
                .presentationDetents([.height(330)])
        }
    }
}
