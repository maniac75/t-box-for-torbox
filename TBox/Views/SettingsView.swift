import SwiftUI
import UniformTypeIdentifiers
import UIKit
import UserNotifications

struct SettingsView: View {
    @ObservedObject private var updates = UpdateChecker.shared
    @EnvironmentObject private var state: AppState
    @Environment(\.openURL) private var openURL
    @AppStorage("assistant.show") private var showAssistant = true
    @State private var lockOn = AppLock.enabled
    @State private var confirmLogout = false
    @State private var notice: String?
    @State private var travel: TravelHint = .none
    @State private var openServer = false
    @State private var openTags = false
    @State private var showUpdate = false
    /// Usenet y RSS son del plan Pro de TorBox: solo se muestran a quien lo tiene.
    private var showsPro: Bool {
        #if DEBUG
        if Demo.isOn { return true }
        #endif
        return state.user?.isPro == true
    }
    #if DEBUG
    @State private var demoUsage = false
    @State private var demoTorBoxSettings = false
    @State private var demoTransfers = false
    @State private var demoServices = false
    @State private var demoUsenet = false
    @State private var demoRSS = false
    @State private var demoRSSEdit = false
    #endif
    @StateObject private var status = ServiceStatusModel()
    @State private var serverCode: String? = ServerPrefs.accountCDN

    var body: some View {
        NavigationStack {
            Form {
                TravelHintCard(hint: $travel) { openServer = true }
                if updates.updateAvailable, updates.latestVersion != nil {
                    Section {
                        Button { showUpdate = true } label: {
                            Label(String(format: L("T-Box %@ disponible"), updates.latestLabel), systemImage: "arrow.down.app.fill")
                                .font(.headline)
                        }
                    } footer: {
                        Text(String(format: L("Tienes la %@. Toca para elegir cómo actualizar."), updates.currentLabel))
                    }
                }

                Section {
                    NavigationLink { AccountsView() } label: { accountCard }
                }

                if state.user?.isFree == true {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Pasa a un plan pagado").font(.headline)
                            Text("Con un plan pagado tienes descargas web (YouTube, Instagram, Mega…) y más descargas simultáneas. Usando el código de referido de T-Box recibes días extra al comprar.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Link(destination: AppConfig.referralURL) {
                            Label("Ver planes con código de referido", systemImage: "gift")
                        }
                    }
                }

                Section("Tu TorBox") {
                    NavigationLink { UsageView() } label: {
                        Label("Uso de la cuenta", systemImage: "chart.bar")
                    }
                    NavigationLink { TransfersView() } label: {
                        Label("Envíos a otros servicios", systemImage: "paperplane")
                    }
                    NavigationLink { ServerView(status: status) } label: {
                        TorBoxRow(model: status, server: serverCode)
                    }
                    NavigationLink { TorBoxSettingsView() } label: {
                        Label("Ajustes de TorBox", systemImage: "slider.horizontal.3")
                    }
                    if showsPro {
                        NavigationLink { UsenetView() } label: {
                            Label("Usenet", systemImage: "newspaper")
                        }
                        NavigationLink { RSSView() } label: {
                            Label("RSS", systemImage: "dot.radiowaves.up.forward")
                        }
                    }
                    Button {
                        if let url = URL(string: "https://torbox.app/dashboard") { openURL(url) }
                    } label: {
                        Label("Abrir torbox.app", systemImage: "safari")
                    }
                }

                Section {
                    NavigationLink { DownloadSettingsView() } label: {
                        Label("Descargas", systemImage: "arrow.down.circle")
                    }
                    NavigationLink { LibrarySettingsView() } label: {
                        Label("Biblioteca y reproducción", systemImage: "play.rectangle")
                    }
                    NavigationLink { ServicesView() } label: {
                        Label("Servicios conectados", systemImage: "link")
                    }
                    NavigationLink { TagsView() } label: {
                        Label("Etiquetas", systemImage: "tag")
                    }
                    NavigationLink { NotificationSettingsView() } label: {
                        Label("Avisos", systemImage: "bell")
                    }
                    NavigationLink { BackupView() } label: {
                        Label("Respaldo de ajustes", systemImage: "externaldrive")
                    }
                    Toggle(isOn: $showAssistant) {
                        Label("Pestaña Asistente", systemImage: "sparkles")
                    }
                    Toggle(isOn: Binding(get: { lockOn }, set: { wanted in
                        Task {
                            if AppLock.available {
                                _ = await AppLock.shared.setEnabled(wanted)
                            } else {
                                notice = L("Para bloquear T-Box, primero ponle un código a tu iPhone en Ajustes.")
                            }
                            lockOn = AppLock.enabled
                        }
                    })) {
                        Label(String(format: L("Bloquear con %@"), AppLock.methodName), systemImage: "lock")
                    }
                } header: {
                    Text("Ajustes de la app")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("El asistente es de TorBox: revisa tu cuenta y hace cambios por ti. Se apaga del todo en torbox.app › Settings.")
                        Text("Pide identificarte cada vez que abres T-Box o vuelves a ella, y tapa su contenido en el selector de apps. El widget, Atajos y Compartir siguen funcionando sin desbloquear.")
                    }
                }

                Section {
                    NavigationLink { HelpSettingsView() } label: {
                        Label("Ayuda y diagnóstico", systemImage: "lifepreserver")
                    }
                    NavigationLink { SupportSettingsView() } label: {
                        Label("Apoyar T-Box", systemImage: "heart")
                    }
                    // Siempre a mano, también sin actualización pendiente: para reinstalar o cambiar de tienda.
                    Button { showUpdate = true } label: {
                        Label("Instalar o actualizar T-Box", systemImage: "arrow.down.app")
                    }
                    NavigationLink { AboutView() } label: {
                        Label("Acerca de T-Box", systemImage: "info.circle")
                    }
                } header: {
                    Text(verbatim: "T-Box")
                }

                Section {
                    Button("Cerrar sesión", role: .destructive) { confirmLogout = true }
                } footer: {
                    Text("\(AppConfig.displayName) \(appVersion) · " + L("Cliente no oficial para TorBox, sin relación con TorBox. Si vuelves a firmar la app con otro certificado, puede que tengas que iniciar sesión de nuevo."))
                }
            }
            .navigationTitle("Cuenta")
            .task {
                await updates.check(minInterval: 300)
                if state.user == nil { await state.refresh() }
                if state.referral == nil { await state.loadReferral() }
                travel = await ServerTester.travelHint(state.api)
                if let cdn = try? await state.api.cdnSelection() { ServerPrefs.accountCDN = cdn; serverCode = cdn }
                await status.refresh()
            }
            .onAppear { serverCode = ServerPrefs.accountCDN }
            // «Volver a X» cambia el servidor sin salir de esta pantalla.
            .onChange(of: travel) { _, _ in serverCode = ServerPrefs.accountCDN }
            .sheet(isPresented: $showUpdate) { UpdateView() }
            .navigationDestination(isPresented: $openServer) { ServerView(status: status) }
            .navigationDestination(isPresented: $openTags) { TagsView() }
            #if DEBUG
            .navigationDestination(isPresented: $demoUsage) { UsageView() }
            .navigationDestination(isPresented: $demoTorBoxSettings) { TorBoxSettingsView() }
            .navigationDestination(isPresented: $demoTransfers) { TransfersView() }
            .navigationDestination(isPresented: $demoServices) { ServicesView() }
            .navigationDestination(isPresented: $demoUsenet) { UsenetView() }
            .navigationDestination(isPresented: $demoRSS) { RSSView() }
            .sheet(isPresented: $demoRSSEdit) { RSSEditView(feed: Demo.rssFeeds[0], creating: true) {} }
            #endif
            #if DEBUG
            .task { if Demo.isOn, Demo.screen == "tag-list" { openTags = true } }
            #if DEBUG
            .task {
                if Demo.isOn, Demo.screen == "usage" { demoUsage = true }
                if Demo.isOn, Demo.screen == "torbox-settings" { demoTorBoxSettings = true }
                if Demo.isOn, Demo.screen == "transfers" { demoTransfers = true }
                if Demo.isOn, Demo.screen == "services" { demoServices = true }
                if Demo.isOn, Demo.screen == "usenet" { demoUsenet = true }
                if Demo.isOn, Demo.screen == "rss" { demoRSS = true }
                if Demo.isOn, Demo.screen == "rss-edit" { demoRSSEdit = true }
            }
            #endif
            #endif
            .confirmationDialog("¿Cerrar sesión? Se borra la API key del iPhone.",
                                isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Cerrar sesión", role: .destructive) { state.logout() }
            }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    /// Tarjeta de la cuenta en uso: correo, plan y vencimiento. Lleva a Cuentas.
    private var accountCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 42))
                .foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(state.user?.email ?? L("Cuenta TorBox")).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Text(planLine).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if state.accounts.count > 1 {
                Text("\(state.accounts.count)").foregroundStyle(.secondary)
                    .accessibilityLabel(Text(String(format: L("%d cuentas"), state.accounts.count)))
            }
        }
        .padding(.vertical, 6)
    }

    private var planLine: String {
        let plan = state.user?.planName ?? "—"
        guard let exp = state.user?.premiumExpiresAt else { return plan }
        return plan + " · " + String(format: L("vence el %@"), formatted(exp))
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private func formatted(_ iso: String) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? {
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: iso)
        }()
        guard let d else { return iso }
        return d.formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - Descargas

extension DownloadSettingsView {
    /// Activa la descarga automática. Si ya hay varias cosas con la etiqueta, pregunta antes de bajarlas todas.
    /// Sin la biblioteca completa no se sabe cuántas hay, así que no se activa.
    fileprivate func startAuto() {
        guard state.libraryConfirmed else {
            autoTagged = false
            warnNotLoaded(L("No se activó la descarga automática"))
            return
        }
        let items = state.torrents + state.webDownloads
        let count = AutoDownload.waiting(items).count
        if count >= 2 {
            askExisting = count
        } else {
            AppSettings.autoDownloadTagged = true
            AutoDownload.run(items)
        }
    }

    /// Guarda la etiqueta elegida. Al cambiarla con la descarga activa, pregunta por lo que ya la tiene.
    /// Al salir de la pantalla ya no se puede preguntar: se siguen bajando solo las nuevas, y se dice.
    fileprivate func saveAutoTag(leaving: Bool = false) {
        let clean = autoTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.caseInsensitiveCompare(AppSettings.autoDownloadTag) != .orderedSame else {
            autoTag = AppSettings.autoDownloadTag
            return
        }
        // Sin la biblioteca completa no se sabe qué tiene ya la etiqueta nueva: al cargar se bajaría todo sin preguntar.
        if AppSettings.autoDownloadTagged, !state.libraryConfirmed {
            autoTag = AppSettings.autoDownloadTag
            warnNotLoaded(L("No se cambió la etiqueta"))
            return
        }
        AppSettings.autoDownloadTag = clean
        autoTag = AppSettings.autoDownloadTag
        guard AppSettings.autoDownloadTagged else { return }
        let items = state.torrents + state.webDownloads
        let count = AutoDownload.waiting(items).count
        if count < 2 {
            AutoDownload.run(items)
        } else if leaving {
            AutoDownload.skipExisting(items)
            Toaster.shared.show(String(format: L("La etiqueta ahora es «%@»"), AppSettings.autoDownloadTag),
                                detail: L("Se bajará solo lo que etiquetes desde ahora. Lo que ya la tenía, bájalo desde la biblioteca."))
        } else {
            AppSettings.autoDownloadTagged = false
            askExisting = count
        }
    }

    private func warnNotLoaded(_ title: String) {
        Toaster.shared.show(title, detail: L("Tu biblioteca todavía no termina de cargar. Inténtalo de nuevo en un momento."), isError: true)
    }
}

struct DownloadSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var autoTagged = AppSettings.autoDownloadTagged
    @State private var autoTag = AppSettings.autoDownloadTag
    @State private var askExisting = 0
    @State private var unzip = AppSettings.unzipAfterDownload
    @State private var multipart = AppSettings.multipartDownloads
    @State private var wifiOnly = AppSettings.wifiOnly
    @State private var cellularAsk = CellularGuard.threshold
    @State private var autoClean = AppSettings.deleteAfterDownload
    @State private var confirmAutoClean = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Carpeta", value: L("Archivos › En mi iPhone › T-Box"))
                Toggle("Descomprimir .zip al terminar", isOn: $unzip)
                    .onChange(of: unzip) { _, v in AppSettings.unzipAfterDownload = v }
            } footer: {
                Text("Lo que bajes queda en la carpeta T-Box de la app Archivos, aunque la app esté cerrada. Para llevar un archivo a iCloud u otra carpeta, mantenlo presionado en «En el iPhone» y elige compartir.")
            }

            Section {
                Toggle("Descarga rápida en varias partes", isOn: $multipart)
                    .onChange(of: multipart) { _, v in AppSettings.multipartDownloads = v }
            } footer: {
                Text("Pide los archivos de más de 32 MB en 4 a 6 partes a la vez y las une al final. Si algo falla, desactívala.")
            }

            Section {
                Toggle("Bajar automáticamente lo etiquetado", isOn: $autoTagged)
                    .onChange(of: autoTagged) { _, v in
                        if v {
                            startAuto()
                        } else {
                            AppSettings.autoDownloadTagged = false
                        }
                    }
                LabeledContent("Etiqueta") {
                    TextField("iphone", text: $autoTag)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { saveAutoTag() }
                }
            } footer: {
                Text(String(format: L("Ponle la etiqueta «%@» a algo en TorBox y T-Box lo baja al iPhone apenas esté listo. Con la app abierta parte al tiro; con la app cerrada, cuando iOS le da un momento (de minutos a horas). Si trae varios archivos baja como .zip."), AppSettings.autoDownloadTag))
            }
            .confirmationDialog(String(format: L("Ya hay %d descargas listas con esa etiqueta"), askExisting),
                                isPresented: Binding(get: { askExisting > 0 }, set: { if !$0 { askExisting = 0 } }),
                                titleVisibility: .visible) {
                Button("Bajarlas ahora") {
                    AppSettings.autoDownloadTagged = true
                    AutoDownload.run(state.torrents + state.webDownloads)
                }
                Button("Solo las nuevas") {
                    AutoDownload.skipExisting(state.torrents + state.webDownloads)
                    AppSettings.autoDownloadTagged = true
                }
                Button("Cancelar", role: .cancel) {
                    if !AppSettings.autoDownloadTagged { autoTagged = false }
                }
            }

            Section {
                Toggle("Descargar solo con wifi", isOn: $wifiOnly)
                    .onChange(of: wifiOnly) { _, v in AppSettings.wifiOnly = v }
                Picker("Con datos móviles, preguntar", selection: $cellularAsk) {
                    ForEach(CellularRule.choices, id: \.self) { size in
                        if size == 0 { Text("Nunca").tag(size) }
                        else { Text(String(format: L("Sobre %@"), Fmt.bytes(size))).tag(size) }
                    }
                }
                .onChange(of: cellularAsk) { _, v in CellularGuard.threshold = v }
                .disabled(wifiOnly)
            } footer: {
                Text(String(format: L("Con «solo con wifi», las descargas nuevas esperan hasta que haya wifi. Si prefieres usar datos móviles pero con cuidado, elige un tamaño: sobre ese peso, T-Box pregunta antes de bajar. Bajan %d a la vez y las demás esperan su turno. Antes de empezar, T-Box revisa que el archivo quepa en el iPhone."),
                            DownloadManager.maxSimultaneous))
            }

            Section {
                Toggle("Borrar de TorBox lo que ya bajé al iPhone", isOn: Binding(get: { autoClean }, set: { wanted in
                    if wanted { confirmAutoClean = true }
                    else { autoClean = false; AppSettings.deleteAfterDownload = false }
                }))
            } header: {
                Text("Limpieza automática")
            } footer: {
                Text("Cuando una descarga al iPhone termina y trae el elemento completo (su único archivo, o todos juntos en un .zip), T-Box lo borra de tu cuenta de TorBox. Si bajas solo algunos archivos de un elemento, no borra nada. Solo actúa con la app abierta o recién usada.")
            }
        }
        .navigationTitle("Descargas")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { saveAutoTag(leaving: true) }
        .confirmationDialog("¿Activar la limpieza automática?", isPresented: $confirmAutoClean, titleVisibility: .visible) {
            Button("Activar", role: .destructive) { autoClean = true; AppSettings.deleteAfterDownload = true }
        } message: {
            Text("Desde ahora, lo que bajes completo al iPhone se borra de TorBox al terminar. Lo borrado de TorBox no se puede recuperar; el archivo queda solo en tu iPhone.")
        }
    }
}

// MARK: - Biblioteca y reproducción

struct LibrarySettingsView: View {
    @EnvironmentObject private var state: AppState
    @AppStorage("library.cleanTitles") private var cleanTitles = true
    @AppStorage("library.hideNames") private var hideNames = false
    @AppStorage("player.preferred") private var preferred = "builtin"
    @AppStorage("player.hidden") private var hiddenPlayers = ""
    @State private var installed = Set<ExternalPlayer>()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let visible = ExternalPlayer.visible(installed: installed, hidden: hiddenPlayers)
        Form {
            Section {
                Toggle("Títulos limpios en la biblioteca", isOn: $cleanTitles)
                Toggle("Ocultar nombres", isOn: $hideNames)
                LabeledContent("Torrents", value: "\(state.torrents.count)")
                LabeledContent("Descargas web", value: "\(state.webDownloads.count)")
            } footer: {
                Text("Los títulos limpios muestran «Nombre (2024)» en vez del nombre técnico. El nombre original sigue visible al abrir cada elemento.")
            }

            Section {
                Picker("Reproductor preferido", selection: Binding(
                    get: { ExternalPlayer.effectivePreferred(preferred, visible: visible) }, set: { preferred = $0 })) {
                    Text(verbatim: "T-Box").tag("builtin")
                    ForEach(visible, id: \.rawValue) { Text(verbatim: $0.name).tag($0.rawValue) }
                }
            } footer: {
                Text("Aparece primero al tocar un video. T-Box reproduce MP4, MKV y la mayoría de los formatos, y recuerda dónde quedaste.")
            }

            Section {
                ForEach(ExternalPlayer.allCases, id: \.rawValue) { player in
                    let isInstalled = installed.contains(player)
                    Toggle(isOn: Binding(get: { visible.contains(player) },
                                         set: { hiddenPlayers = player.setHidden(!$0, in: hiddenPlayers) })) {
                        Text(verbatim: player.name)
                        if !isInstalled { Text("No instalado") }
                    }
                    .disabled(!isInstalled)
                    .opacity(isInstalled ? 1 : 0.45)
                }
            } header: {
                Text("Otros reproductores")
            } footer: {
                Text("Para usar uno atenuado, instala esa app. Los que apagues no aparecen en el menú de los videos.")
            }

            Section {
                Text("Para mandar enlaces desde Instagram, YouTube, Safari u otra app, usa Compartir › T-Box. Tocar un magnet en Safari también abre la app.")
                Text("También puedes agregar enlaces desde la app Atajos, con la acción «Agregar a TorBox», y poner el widget de T-Box en la pantalla de inicio o en la de bloqueo.")
            } header: {
                Text("Otras formas de agregar")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .onAppear { installed = ExternalPlayer.installed }
        // Al volver de instalar o borrar una app.
        .onChange(of: scenePhase) { _, phase in if phase == .active { installed = ExternalPlayer.installed } }
        .navigationTitle("Biblioteca y reproducción")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Avisos

struct NotificationSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var notificationsOn = Notifier.enabled
    @State private var outageAlerts = AppSettings.outageAlerts
    @State private var planAlert = AppSettings.planAlert
    @State private var seedingAlert = AppSettings.seedingAlert
    @State private var ntfyTopic = AppSettings.ntfyTopic
    @State private var confirmNtfy = false
    /// Webhook ajeno que la cuenta ya tiene en TorBox (solo el dominio), para avisar que se va a reemplazar.
    @State private var existingWebhook: String?
    @State private var busy = false
    @State private var notice: String?
    /// iOS tiene negado el permiso: los avisos encendidos aquí no llegan.
    @State private var denied = false
    @Environment(\.scenePhase) private var scenePhase

    private static var blockedText: String {
        L("iOS tiene bloqueadas las notificaciones de T-Box. Actívalas en Ajustes › Apps › T-Box › Notificaciones.")
    }

    var body: some View {
        Form {
            Section {
                NavigationLink { NoticesView() } label: {
                    Label("Avisos de TorBox", systemImage: "tray.full")
                }
            } footer: {
                Text("Los mismos avisos que ves en la web de TorBox.")
            }

            Section {
                Toggle("Notificaciones", isOn: $notificationsOn)
                    .onChange(of: notificationsOn) { _, v in
                        Notifier.enabled = v
                        PlanAlert.update(user: state.user)
                        if v { Task { await askPermission() } }
                    }
                if denied && notificationsOn {
                    Label(Self.blockedText, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                }
                Button("Probar notificación") {
                    Task {
                        if await askPermission() {
                            Notifier.post(L("T-Box"), detail: L("Las notificaciones funcionan."), id: "test-\(Date().timeIntervalSince1970)")
                        } else {
                            notice = Self.blockedText
                        }
                    }
                }
                .disabled(!notificationsOn)
            } header: {
                Text("Avisos")
            } footer: {
                Text("Avisa cuando termina una descarga al iPhone y cuando algo queda listo en TorBox. Con la app cerrada, iOS decide cada cuánto revisar TorBox (de minutos a horas).")
            }

            Section {
                Toggle("Avisarme antes de que venza mi plan", isOn: $planAlert)
                    .onChange(of: planAlert) { _, v in
                        AppSettings.planAlert = v
                        PlanAlert.update(user: state.user)
                        if v { Task { await askPermission() } }
                    }
                    .disabled(!notificationsOn)
            } footer: {
                Text("Tres avisos antes de que venza tu plan de TorBox: siete días antes, el día anterior y el día que vence. Quedan programados en el iPhone, así que llegan aunque no abras la app.")
            }

            Section {
                Toggle("Avisarme antes de que un torrent deje de sembrar", isOn: $seedingAlert)
                    .onChange(of: seedingAlert) { _, v in
                        AppSettings.seedingAlert = v
                        SeedingAlert.update(state.torrents)
                        if v { Task { await askPermission() } }
                    }
                    .disabled(!notificationsOn)
            } footer: {
                Text("Un aviso dos horas antes de que TorBox deje de sembrar un torrent, para los que tienen fecha de término. Sirve si cuidas tu proporción en trackers privados.")
            }

            Section {
                Toggle("Avisarme si TorBox se cae", isOn: $outageAlerts)
                    .onChange(of: outageAlerts) { _, v in
                        AppSettings.outageAlerts = v
                        if v { Task { await askPermission() } }
                    }
                    .disabled(!notificationsOn)
                Link(destination: StatusPage.pageURL) {
                    Label("Avisos al instante en la página de estado", systemImage: "bell.badge")
                }
            } header: {
                Text("Caídas de TorBox")
            } footer: {
                Text("Avisa solo si la página de estado de TorBox marca como caída la API, los torrents, las descargas web o el servidor de tu cuenta, y otra vez cuando vuelve. Depende de cuándo iOS deje revisar, así que puede llegar con atraso. Para enterarte al instante, suscríbete en la página de estado (toca «Get updates»).")
            }

            Section {
                if let topic = ntfyTopic {
                    LabeledContent("Tema", value: topic)
                    Button("Copiar tema") {
                        UIPasteboard.general.string = topic
                        notice = L("Tema copiado")
                    }
                    Link("Abrir en ntfy.sh", destination: URL(string: "https://ntfy.sh/\(topic)")!)
                    Button("Enviar aviso de prueba") { Task { await ntfyTest() } }.disabled(busy)
                    Button("Desactivar", role: .destructive) { Task { await ntfyDisable() } }.disabled(busy)
                } else {
                    Button("Activar avisos instantáneos con ntfy") { Task { await ntfyAsk() } }.disabled(busy)
                }
            } header: {
                Text("Avisos instantáneos (experimental)")
            } footer: {
                Text("TorBox envía un aviso a ntfy apenas termina algo, aunque T-Box esté cerrada. Instala la app gratuita ntfy y suscríbete al tema que aparece aquí. El tema es aleatorio: quien no lo conozca no ve tus avisos.")
            }
        }
        .navigationTitle("Avisos")
        .navigationBarTitleDisplayMode(.inline)
        .task { await checkPermission() }
        // Al volver de Ajustes de iOS.
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await checkPermission() } } }
        .confirmationDialog("¿Activar avisos instantáneos?", isPresented: $confirmNtfy, titleVisibility: .visible) {
            Button("Activar") { Task { await ntfyEnable() } }
        } message: {
            if let existingWebhook {
                Text(String(format: L("Ya tienes un webhook configurado en TorBox (%@). Si activas esto, se reemplaza por el de ntfy.sh."), existingWebhook))
            } else {
                Text("T-Box configurará en tu cuenta de TorBox un webhook hacia ntfy.sh. Puedes desactivarlo cuando quieras.")
            }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func checkPermission() async {
        denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    @discardableResult
    private func askPermission() async -> Bool {
        let granted = await Notifier.requestPermission()
        await checkPermission()
        return granted
    }

    /// Antes de activar, mira si la cuenta ya tiene un webhook de otra cosa: activar lo reemplazaría.
    /// Si no se puede leer, no se ofrece activar.
    private func ntfyAsk() async {
        busy = true
        defer { busy = false }
        let settings: JSONValue
        do {
            settings = try await state.api.accountSettings()
        } catch {
            if !TorBoxAPI.isCancellation(error) {
                notice = String(format: L("No se pudo revisar si tu cuenta ya tiene un webhook, así que no se activó nada: %@"), error.localizedDescription)
            }
            return
        }
        let current = settings["webhook_url"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        let topic = current.flatMap(AccountTopics.topic(inWebhook:))
        if let topic, !isOff(settings["webhook_notifications"]) {
            // Ya estaba activo en la cuenta: se recupera su tema en vez de crear otro.
            AppSettings.ntfyTopic = topic
            ntfyTopic = topic
            notice = L("Ya estaban activados en tu cuenta. Este es tu tema.")
            return
        }
        if let current, topic == nil {
            existingWebhook = URL(string: current)?.host ?? current
        } else {
            existingWebhook = nil
        }
        confirmNtfy = true
    }

    private func isOff(_ value: JSONValue?) -> Bool {
        if case .bool(false)? = value { return true }
        return value?.intValue == 0
    }

    private func ntfyEnable() async {
        busy = true
        defer { busy = false }
        let alphabet = Array("abcdefghijkmnopqrstuvwxyz23456789")
        let topic = "tbox-" + String((0..<18).map { _ in alphabet.randomElement()! })
        do {
            try await state.api.editSettings(["webhook_notifications": true,
                                              "webhook_url": "https://ntfy.sh/\(topic)"])
            AppSettings.ntfyTopic = topic
            ntfyTopic = topic
            notice = L("Listo. Suscríbete a este tema en la app ntfy y envía un aviso de prueba.")
        } catch {
            notice = error.localizedDescription
        }
    }

    private func ntfyTest() async {
        busy = true
        defer { busy = false }
        do { notice = try await state.api.sendTestNotification() ?? L("Aviso de prueba enviado") }
        catch { notice = error.localizedDescription }
    }

    private func ntfyDisable() async {
        busy = true
        defer { busy = false }
        do {
            try await state.api.editSettings(["webhook_notifications": false, "webhook_url": ""])
            AppSettings.ntfyTopic = nil
            ntfyTopic = nil
        } catch {
            notice = error.localizedDescription
        }
    }
}

// MARK: - Apoyar

struct SupportSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var confirmReferral = false
    @State private var busy = false
    @State private var notice: String?

    var body: some View {
        Form {
            Section {
                Link(destination: AppConfig.koFiURL) {
                    Label("Invítame un café", systemImage: "cup.and.saucer")
                }
                .simultaneousGesture(TapGesture().onEnded { SupportRule.markTapped() })
                Link(destination: AppConfig.sponsorsURL) {
                    Label("Patrocinar en GitHub", systemImage: "heart")
                }
                .simultaneousGesture(TapGesture().onEnded { SupportRule.markTapped() })
                Button { confirmReferral = true } label: {
                    Label("Agregar código de referido de T-Box", systemImage: "gift")
                }
                .disabled(busy)
            } footer: {
                Text("T-Box es gratis y siempre lo será. Estas opciones son voluntarias. El código de referido no te cuesta nada: ambos reciben días extra en tus próximas compras, y solo se envía si lo confirmas.")
            }

            Section {
                ShareLink(item: AppConfig.shareURL, message: Text(AppConfig.shareMessage)) {
                    Label("Compartir T-Box", systemImage: "square.and.arrow.up")
                }
                Link(destination: AppConfig.repoURL) {
                    Label("Darle una estrella en GitHub", systemImage: "star")
                }
            }

            if let code = state.referral?.code, let link = state.referral?.shareURL {
                Section {
                    LabeledContent("Tu código", value: code)
                    if let n = state.referral?.count {
                        LabeledContent("Cuentas referidas", value: "\(n)")
                    }
                    ShareLink(item: link) { Label("Compartir tu enlace de referido", systemImage: "square.and.arrow.up") }
                    Button("Copiar código") { UIPasteboard.general.string = code; notice = L("Código copiado") }
                } header: {
                    Text("Invita a tus amigos")
                } footer: {
                    Text("Si alguien compra un plan con tu enlace, TorBox les da días extra a ambos.")
                }
            }
        }
        .navigationTitle("Apoyar T-Box")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Asociar tu cuenta al código de referido de T-Box?",
                            isPresented: $confirmReferral, titleVisibility: .visible) {
            Button("Agregar código") { Task { await addReferral() } }
        } message: {
            Text("TorBox decidirá si se puede aplicar a tu cuenta.")
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task { if state.referral == nil { await state.loadReferral() } }
    }

    private func addReferral() async {
        busy = true
        defer { busy = false }
        do {
            let msg = try await state.api.addReferral(AppConfig.referralCode)
            notice = msg ?? L("Código agregado")
        } catch {
            notice = error.localizedDescription
        }
    }
}

// MARK: - Ayuda y diagnóstico

struct HelpSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var shareURL: IdentifiedURL?
    @State private var notice: String?

    var body: some View {
        Form {
            Section {
                Link(destination: AppConfig.bugReportURL) {
                    Label("Reportar un error", systemImage: "ladybug")
                }
                Link(destination: AppConfig.featureRequestURL) {
                    Label("Sugerir una mejora", systemImage: "lightbulb")
                }
                Link(destination: AppConfig.discussionsURL) {
                    Label("Preguntas y comunidad", systemImage: "bubble.left.and.bubble.right")
                }
            } header: {
                Text("Opina")
            } footer: {
                Text("Se abre GitHub (necesitas una cuenta gratuita). Al reportar un error, la versión de la app y de iOS ya van completadas. Ayuda mucho adjuntar el diagnóstico de más abajo: la API key va censurada.")
            }

            Section {
                Link(destination: AppConfig.discordURL) {
                    Label("Servidor de Discord", systemImage: "bubble.left.and.text.bubble.right")
                }
            } footer: {
                Text("Ayuda, ideas y novedades de cada versión, en español o en inglés.")
            }

            Section("Diagnóstico") {
                Button {
                    if let file = Diagnostics.shared.exportFile(plan: state.user?.planName, background: [BackgroundCheck.summary, ServerPrefs.diagnosticsLine, "TorBox status: " + ServiceSummary.lastSeen].joined(separator: "\n")) {
                        shareURL = IdentifiedURL(url: file)
                    } else {
                        notice = L("No se pudo crear el archivo del diagnóstico. Revisa que el iPhone tenga espacio libre.")
                    }
                } label: {
                    Label("Exportar diagnóstico", systemImage: "doc.text.magnifyingglass")
                }
                Button("Borrar registro", role: .destructive) {
                    Diagnostics.shared.clear()
                    notice = L("Registro borrado")
                }
            }
        }
        .navigationTitle("Ayuda y diagnóstico")
        .navigationBarTitleDisplayMode(.inline)
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $shareURL) { item in
            ShareSheet(items: [item.url])
        }
    }
}
