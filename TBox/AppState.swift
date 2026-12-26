import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    nonisolated static let keyAccount = "torbox_api_key"
    /// La lista de cuentas guardadas, también en el llavero.
    nonisolated static let accountsAccount = "torbox_accounts"

    @Published private(set) var apiKey: String?
    /// Todas las cuentas de TorBox guardadas en el iPhone; la que está en uso es la de `apiKey`.
    @Published private(set) var accounts: [SavedAccount] = []
    @Published var torrents: [Torrent] = []
    @Published var webDownloads: [Torrent] = []
    @Published var user: UserInfo? {
        didSet {
            PlanAlert.update(user: user)
            rememberAccount()
        }
    }
    @Published var isLoading = false
    /// Pasa a true cuando termina el primer refresco: hasta entonces se muestra la pantalla de carga animada.
    @Published var didLoadOnce = false
    @Published var errorMessage: String?
    /// Si la biblioteca no carga y la página de estado de TorBox reporta problemas, se dice aquí
    /// (así se sabe que no es el internet del usuario).
    @Published var serviceHint: String?
    private var serviceHintCheckedAt: Date?
    @Published var queuedTorrents: [QueuedItem] = []
    @Published var queuedWeb: [QueuedItem] = []
    @Published var referral: ReferralInfo?
    /// Mira la página de estado de TorBox, como mucho cada 2 minutos.
    private func checkServiceStatus() {
        if let at = serviceHintCheckedAt, Date().timeIntervalSince(at) < 120 { return }
        serviceHintCheckedAt = Date()
        Task {
            let summary = ServiceSummary.make(await StatusPage.fetch(), accountCDN: ServerPrefs.accountCDN)
            switch summary.level {
            case .down, .degraded, .maintenance:
                serviceHint = summary.text
                Diagnostics.logOnce("status.hint", "Library error while TorBox status says: \(summary.text)")
            case .ok, .unknown:
                serviceHint = nil
            }
        }
    }

    /// Favoritos: se guardan solo en el iPhone ("torrent-123", "web-45").
    @Published private(set) var favorites: Set<String> =
        Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? [])

    func queued(_ kind: ItemKind) -> [QueuedItem] { kind == .torrent ? queuedTorrents : queuedWeb }
    private var transientFailures = 0

    /// Entradas desde Safari, Archivos o un Atajo; abren la hoja única de "Agregar".
    @Published var showAdd = false
    /// Descarga que hay que abrir en la biblioteca (viene de la búsqueda del iPhone).
    @Published var pendingOpen: ItemRef?
    @Published var incomingText: String?
    @Published var incomingTorrentFiles: [URL] = []
    /// Por qué no se pudo leer un archivo que llegó desde otra app; la hoja Agregar lo muestra.
    @Published var incomingFileError: String?

    private var tracker = ReadyTracker()

    let api: TorBoxAPI
    private var pollTask: Task<Void, Never>?

    init() {
        #if DEBUG
        if Demo.isOn {
            // Capturas en el simulador: biblioteca de muestra, sin llavero ni red.
            api = TorBoxAPI(apiKey: nil)
            apiKey = "demo"
            torrents = Demo.torrents
            webDownloads = Demo.web
            user = Demo.user
            accounts = [SavedAccount(key: "demo", email: Demo.user?.email, plan: Demo.user?.plan)]
            favorites = Demo.favorites
            didLoadOnce = true
            return
        }
        #endif
        let stored = Keychain.load(account: Self.keyAccount)
        apiKey = stored
        api = TorBoxAPI(apiKey: stored)
        Diagnostics.shared.setSecret(stored)
        if let stored, !stored.isEmpty { shareKeyWithExtension(stored) }
        // Quien viene de una versión de una sola cuenta parte con esa cuenta en la lista.
        var saved = AccountList.decode(Keychain.load(account: Self.accountsAccount))
        if let stored, !stored.isEmpty, !saved.contains(where: { $0.key == stored }) {
            saved = AccountList.upsert(saved, key: stored, email: nil, plan: nil)
            Keychain.save(AccountList.encode(saved), account: Self.accountsAccount)
        }
        accounts = saved
        // Las descargas al iPhone piden por aquí un enlace nuevo cuando el anterior venció.
        let client = api
        DownloadManager.linkProvider = { source in
            try await client.downloadLink(source.kind, id: source.itemID, fileID: source.fileID, zip: source.zip)
        }
        DownloadManager.finishedHandler = { [weak self] source in
            Task { @MainActor in await self?.cleanAfterDownload(source) }
        }
        if let stored, !stored.isEmpty { showSavedLibrary(for: stored) }
    }

    /// Copia la key al llavero compartido para que la extensión de Compartir pueda enviar directo.
    private func shareKeyWithExtension(_ key: String) {
        if !SharedKeychain.save(key) { Diagnostics.log("SHARE keychain group not available; the share extension will open T-Box instead") }
    }

    var isLoggedIn: Bool { !(apiKey ?? "").isEmpty }

    /// true solo en la compilación de pruebas arrancada en modo demostración (ver `Demo`): no se consulta TorBox.
    private var isDemo: Bool {
        #if DEBUG
        return Demo.isOn
        #else
        return false
        #endif
    }

    // MARK: Sesión

    func login(with key: String) async -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        api.apiKey = trimmed
        Diagnostics.shared.setSecret(trimmed)
        do {
            let fresh = try await api.me()
            // Al cambiar de cuenta, nada de la anterior debe quedar a la vista de la nueva.
            if let old = apiKey, !old.isEmpty, old != trimmed { await clearAccountData() }
            Keychain.save(trimmed, account: Self.keyAccount)
            shareKeyWithExtension(trimmed)
            apiKey = trimmed
            user = fresh
            errorMessage = nil
            await refresh()
            return true
        } catch {
            api.apiKey = apiKey
            Diagnostics.shared.setSecret(apiKey)
            Diagnostics.log("LOGIN failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Cierra la sesión de la cuenta en uso y la saca de la lista. Si hay otra cuenta guardada, la app
    /// sigue con esa; si no, vuelve a la pantalla de inicio.
    func logout() {
        guard !isDemo else { return }
        let leaving = apiKey
        if let leaving { saveAccounts(AccountList.removing(accounts, key: leaving)) }
        refreshTask?.cancel()
        refreshTask = nil
        resetAccountState()
        if let next = accounts.first {
            Keychain.save(next.key, account: Self.keyAccount)
            shareKeyWithExtension(next.key)
            api.apiKey = next.key
            apiKey = next.key
            Diagnostics.shared.setSecret(next.key)
            Task { await refresh() }
            return
        }
        stopPolling()
        Keychain.delete(account: Self.keyAccount)
        SharedKeychain.delete()
        PixeldrainKey.value = nil
        CloudAccess.disconnect()
        apiKey = nil
        api.apiKey = nil
        Diagnostics.shared.setSecret(nil)
    }

    /// Cambia a otra cuenta guardada. Devuelve nil si resultó, o el motivo si no (la app sigue en la anterior).
    func switchAccount(to account: SavedAccount) async -> String? {
        guard account.key != apiKey, !isDemo else { return nil }
        if await login(with: account.key) { return nil }
        let reason = errorMessage
        errorMessage = nil
        return reason ?? L("No se pudo cambiar de cuenta.")
    }

    /// Saca una cuenta de la lista. Si es la que está en uso, equivale a cerrar su sesión.
    func removeAccount(_ account: SavedAccount) {
        guard !isDemo else { return }
        if account.key == apiKey { logout() } else { saveAccounts(AccountList.removing(accounts, key: account.key)) }
    }

    private func saveAccounts(_ list: [SavedAccount]) {
        accounts = list
        if list.isEmpty {
            Keychain.delete(account: Self.accountsAccount)
        } else {
            Keychain.save(AccountList.encode(list), account: Self.accountsAccount)
        }
    }

    /// Anota en la lista la cuenta en uso, con su correo y su plan.
    private func rememberAccount() {
        guard !isDemo, let key = apiKey, !key.isEmpty, let user else { return }
        let updated = AccountList.upsert(accounts, key: key, email: user.email, plan: user.plan)
        if updated != accounts { saveAccounts(updated) }
    }

    /// Espera a que termine lo que se estaba cargando de la cuenta anterior y borra sus datos.
    private func clearAccountData() async {
        if let running = refreshTask {
            running.cancel()
            await running.value
            refreshTask = nil
        }
        resetAccountState()
    }

    /// Lo que es de una cuenta y no debe verse en otra.
    private func resetAccountState() {
        torrents = []
        webDownloads = []
        user = nil
        queuedTorrents = []
        queuedWeb = []
        referral = nil
        errorMessage = nil
        didLoadOnce = false
        transientFailures = 0
        singleFetchWorks = true
        libraryConfirmed = false
        LibraryCache.clear()
        // Los favoritos se conservan: van por el id que TorBox le da a cada descarga, así que otra cuenta
        // no los ve, y al volver a entrar con la misma siguen ahí.
        UserDefaults.standard.removeObject(forKey: "ready.pending")
        tracker = ReadyTracker()
        UserDefaults.standard.removeObject(forKey: AssistantView.sessionKey)
        AppSettings.ntfyTopic = nil
    }

    // MARK: Datos

    /// Lo que TorBox está procesando ahora (sin contar los que fallaron).
    var activeInTorBox: [Torrent] {
        (torrents + webDownloads).filter(\.isInProgress)
    }

    func items(_ kind: ItemKind) -> [Torrent] {
        kind == .torrent ? torrents : webDownloads
    }

    private func favKey(_ t: Torrent) -> String { "\(t.kind.rawValue)-\(t.id)" }

    func isFavorite(_ t: Torrent) -> Bool { favorites.contains(favKey(t)) }

    func toggleFavorite(_ t: Torrent) {
        let k = favKey(t)
        if favorites.contains(k) { favorites.remove(k) } else { favorites.insert(k) }
        UserDefaults.standard.set(Array(favorites), forKey: "favorites")
    }

    /// Marca o desmarca varios como favoritos de una vez.
    func setFavorite(_ list: [Torrent], _ on: Bool) {
        for t in list {
            if on { favorites.insert(favKey(t)) } else { favorites.remove(favKey(t)) }
        }
        UserDefaults.standard.set(Array(favorites), forKey: "favorites")
    }

    func item(_ ref: ItemRef) -> Torrent? {
        items(ref.kind).first { $0.id == ref.id }
    }

    private var refreshTask: Task<Void, Never>?

    /// Un solo refresco a la vez. Corre fuera del ciclo de vida de las vistas:
    /// si una pantalla desaparece o la tarea que lo pidió se cancela, el refresco igual termina.
    func refresh() async {
        guard isLoggedIn, !isDemo else { return }
        if let running = refreshTask {
            await running.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performRefresh()
        }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func performRefresh() async {
        isLoading = true
        defer { isLoading = false; didLoadOnce = true }
        // Si mientras tanto se cambia de cuenta, lo que llegue ya no es de la cuenta en uso: no se guarda.
        let account = apiKey
        var errors: [String] = []
        var transientOnly = true
        var loaded: Set<ItemKind> = []
        // La cola se consulta aparte y sin mostrar errores: es información complementaria.
        async let qt = try? api.queued(.torrent)
        async let qw = try? api.queued(.web)
        async let t = api.items(.torrent)
        async let w = api.items(.web)
        do { torrents = Self.sorted(try await t); loaded.insert(.torrent) }
        catch where !TorBoxAPI.isCancellation(error) {
            errors.append("Torrents: " + error.localizedDescription)
            if !TorBoxAPI.isTransient(error) { transientOnly = false }
        }
        catch {}
        do { webDownloads = Self.sorted(try await w); loaded.insert(.web) }
        catch where !TorBoxAPI.isCancellation(error) {
            errors.append("Web: " + error.localizedDescription)
            if !TorBoxAPI.isTransient(error) { transientOnly = false }
        }
        catch {}
        if let q = await qt { queuedTorrents = q }
        if let q = await qw { queuedWeb = q }
        // Un corte de red aislado (app en segundo plano, cambio de wifi) no se muestra: se reintenta en la siguiente vuelta.
        if !errors.isEmpty && transientOnly {
            transientFailures += 1
            if transientFailures < 3 { errors.removeAll() }
        } else if errors.isEmpty {
            transientFailures = 0
        }
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
        if errors.isEmpty {
            serviceHint = nil
        } else {
            checkServiceStatus()
        }
        if loaded.count == 2, apiKey == account {
            libraryConfirmed = true
            saveLibrary()
        }
        if !loaded.isEmpty {
            for item in tracker.process(torrents + webDownloads, kinds: loaded) {
                Notifier.announce(L("Listo en TorBox"), detail: item.name, id: "ready-\(item.kind.rawValue)-\(item.id)",
                                ready: ItemRef(kind: item.kind, id: item.id))
            }
            AutoDownload.run(torrents + webDownloads, complete: loaded)
            SeedingAlert.update(torrents)
        }
        if user == nil { user = try? await api.me() }
    }

    private static func sorted(_ list: [Torrent]) -> [Torrent] {
        list.sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
    }

    // MARK: Biblioteca guardada

    /// true cuando TorBox ya entregó la biblioteca completa de esta cuenta: desde ahí lo que hay en memoria
    /// es lo vigente, y se puede guardar.
    private var libraryConfirmed = false

    /// Al abrir, muestra la última biblioteca guardada mientras llega la respuesta de TorBox.
    private func showSavedLibrary(for key: String) {
        Task { [weak self] in
            guard let saved = await LibraryCache.load(owner: LibraryCache.owner(for: key)) else { return }
            guard let self, self.apiKey == key, !self.libraryConfirmed,
                  self.torrents.isEmpty, self.webDownloads.isEmpty else { return }
            self.torrents = saved.torrents
            self.webDownloads = saved.web
        }
    }

    private func saveLibrary() {
        guard libraryConfirmed, !isDemo, let key = apiKey, !key.isEmpty else { return }
        LibraryCache.save(LibrarySnapshot(owner: LibraryCache.owner(for: key), savedAt: Date(),
                                          torrents: torrents, web: webDownloads))
    }

    private var followUp = FinishFollowUp()

    /// Mientras haya algo descargándose en TorBox, lo sigue cada 5 s, y unas vueltas más cuando termina.
    /// Con pocas en curso consulta solo esas; la lista completa (cola, cosas nuevas) va cada 30 s.
    /// Idempotente: si ya está corriendo, no lo reinicia (reiniciarlo cancelaba refrescos a medio camino).
    func startPolling() {
        if isDemo { return }
        if let pollTask, !pollTask.isCancelled { return }
        pollTask = Task { [weak self] in
            var round = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self else { return }
                let active = self.activeInTorBox + self.followUp.next(self.torrents)
                if active.isEmpty { round = 0; continue }
                round += 1
                if active.count <= 4, round % 6 != 0, self.singleFetchWorks {
                    if await self.refreshOnly(active) { continue }
                }
                await self.refresh()
            }
        }
    }

    /// false si TorBox no respondió lo esperado al pedir un elemento suelto: desde ahí se usa siempre la lista completa.
    private var singleFetchWorks = true

    /// Actualiza solo los elementos indicados. Devuelve false si no se pudo (y entonces toca el refresco completo).
    private func refreshOnly(_ list: [Torrent]) async -> Bool {
        var fresh: [Torrent] = []
        for t in list {
            do {
                let item = try await api.item(t.kind, id: t.id)
                guard item.id == t.id else { singleFetchWorks = false; return false }
                fresh.append(item)
            } catch {
                if case APIError.decoding = error { singleFetchWorks = false }
                return false
            }
        }
        for item in fresh {
            if item.kind == .torrent, let i = torrents.firstIndex(where: { $0.id == item.id }) { torrents[i] = item }
            if item.kind == .web, let i = webDownloads.firstIndex(where: { $0.id == item.id }) { webDownloads[i] = item }
        }
        for item in tracker.process(torrents + webDownloads, kinds: Set(fresh.map(\.kind))) {
            Notifier.announce(L("Listo en TorBox"), detail: item.name, id: "ready-\(item.kind.rawValue)-\(item.id)",
                                ready: ItemRef(kind: item.kind, id: item.id))
        }
        AutoDownload.run(fresh)
        return true
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Limpieza automática (opcional): borra de TorBox un elemento que se acaba de bajar completo al iPhone.
    /// Si no se conoce el elemento o la descarga traía solo una parte, no hace nada.
    func cleanAfterDownload(_ source: DownloadSource) async {
        guard AppSettings.deleteAfterDownload, !isDemo,
              let t = item(ItemRef(kind: source.kind, id: source.itemID)),
              AutoClean.coversWholeItem(source, fileCount: t.files.count) else { return }
        do {
            try await api.control(t.kind, id: t.id, operation: "delete")
            if t.kind == .torrent { torrents.removeAll { $0.id == t.id } }
            else { webDownloads.removeAll { $0.id == t.id } }
            saveLibrary()
            Diagnostics.log("AUTOCLEAN deleted \(t.kind.rawValue)-\(t.id) from TorBox after downloading it")
            Toaster.shared.show(L("Borrado de TorBox"), detail: t.name)
        } catch {
            Diagnostics.log("AUTOCLEAN could not delete \(t.kind.rawValue)-\(t.id): \(error.localizedDescription)")
        }
    }

    /// Vuelve a pedir los datos de la cuenta (plan, vencimiento y totales).
    func reloadUser() async {
        guard !isDemo, let fresh = try? await api.me() else { return }
        user = fresh
    }

    func delete(_ t: Torrent) async {
        do {
            try await api.control(t.kind, id: t.id, operation: "delete")
            if t.kind == .torrent { torrents.removeAll { $0.id == t.id } }
            else { webDownloads.removeAll { $0.id == t.id } }
            saveLibrary()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Borra varios, de a uno (TorBox no tiene borrado en lote). Devuelve cuántos fallaron.
    func deleteMany(_ list: [Torrent]) async -> Int {
        var failed = 0
        for t in list {
            do {
                try await api.control(t.kind, id: t.id, operation: "delete")
                if t.kind == .torrent { torrents.removeAll { $0.id == t.id } }
                else { webDownloads.removeAll { $0.id == t.id } }
            } catch {
                failed += 1
                Diagnostics.log("BULK delete \(t.kind.rawValue)-\(t.id) failed: \(error.localizedDescription)")
            }
        }
        saveLibrary()
        return failed
    }

    /// Activa o quita AirLock en varios. Devuelve cuántos fallaron.
    func airlockMany(_ list: [Torrent], on: Bool) async -> Int {
        var failed = 0
        for t in list where t.airlocked != on {
            if await setAirlock(t, on: on) != nil { failed += 1 }
        }
        return failed
    }

    func rename(_ t: Torrent, to name: String) async -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        do { try await api.rename(t.kind, id: t.id, name: clean); await refresh(); return nil }
        catch { return error.localizedDescription }
    }

    func controlQueued(_ q: QueuedItem, kind: ItemKind, operation: String) async {
        do {
            try await api.controlQueued(id: q.id, operation: operation)
            if kind == .torrent { queuedTorrents.removeAll { $0.id == q.id } } else { queuedWeb.removeAll { $0.id == q.id } }
            await refresh()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Intenta iniciar todo lo que está en la cola de TorBox, de a uno (TorBox no acepta «todos» al iniciar).
    /// Devuelve cuántos partieron; los que no caben siguen en la cola.
    func startAllQueued() async -> Int {
        var started = 0
        // Dos rechazos seguidos significan que no quedan cupos: no se insiste con el resto de la cola.
        var refusals = 0
        outer: for (kind, list) in [(ItemKind.torrent, queuedTorrents), (.web, queuedWeb)] {
            for q in list {
                do {
                    try await api.controlQueued(id: q.id, operation: "start")
                    started += 1
                    refusals = 0
                    if kind == .torrent { queuedTorrents.removeAll { $0.id == q.id } } else { queuedWeb.removeAll { $0.id == q.id } }
                } catch {
                    Diagnostics.log("QUEUE start \(q.id) failed: \(error.localizedDescription)")
                    refusals += 1
                    if refusals >= 2 { break outer }
                }
            }
        }
        await refresh()
        return started
    }

    /// Vuelve a leer del iPhone lo que la app tiene en memoria, después de restaurar un respaldo.
    func reloadLocalSettings() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? [])
        PlanAlert.update(user: user)
    }

    func loadReferral() async {
        if isDemo { return }
        referral = try? await api.referralData()
    }

    var currentAPIKey: String? { apiKey }

    /// Activa o quita AirLock. Devuelve el error para mostrarlo junto al control.
    @discardableResult
    func setAirlock(_ t: Torrent, on: Bool) async -> String? {
        do {
            try await api.setAirlock(t.kind, id: t.id, on: on)
            func update(_ list: inout [Torrent]) {
                if let i = list.firstIndex(where: { $0.id == t.id }) { list[i].airlocked = on }
            }
            if t.kind == .torrent { update(&torrents) } else { update(&webDownloads) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Todas las etiquetas en uso en la cuenta, en orden alfabético.
    var allTags: [String] {
        Set((torrents + webDownloads).flatMap(\.tags))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Cambia las etiquetas de un elemento en TorBox. Devuelve el error para mostrarlo.
    func setTags(_ t: Torrent, _ tags: [String]) async -> String? {
        do {
            try await api.setTags(t.kind, id: t.id, tags: tags)
            func update(_ list: inout [Torrent]) {
                if let i = list.firstIndex(where: { $0.id == t.id }) { list[i].tags = tags }
            }
            if t.kind == .torrent { update(&torrents) } else { update(&webDownloads) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func reannounce(_ t: Torrent) async {
        guard t.kind == .torrent else { return }
        do { try await api.control(.torrent, id: t.id, operation: "reannounce"); await refresh() }
        catch { errorMessage = error.localizedDescription }
    }

    /// Reanuda un torrent detenido, deja de sembrar uno que ya terminó o le busca más peers.
    /// Devuelve el error para mostrarlo, o nil si resultó.
    func run(_ operation: TorrentOperation, on t: Torrent) async -> String? {
        guard operation.applies(to: t), !isDemo else { return nil }
        do {
            try await api.control(.torrent, id: t.id, operation: operation.rawValue)
            await refresh()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Lo mismo para varios, de a uno (TorBox solo acepta uno o todos). Devuelve cuántos fallaron.
    func runMany(_ operation: TorrentOperation, on list: [Torrent]) async -> Int {
        guard !isDemo else { return 0 }
        var failed = 0
        for t in list where operation.applies(to: t) {
            do {
                try await api.control(.torrent, id: t.id, operation: operation.rawValue)
            } catch {
                failed += 1
                Diagnostics.log("BULK \(operation.rawValue) torrent-\(t.id) failed: \(error.localizedDescription)")
            }
        }
        await refresh()
        return failed
    }

    // MARK: Entradas externas

    func openAdd(text: String? = nil, files: [URL] = []) {
        incomingText = text
        incomingTorrentFiles = files
        showAdd = true
    }

    /// magnet:…            → agregar (se detecta solo)
    /// archivo .torrent     → agregar torrent
    /// tbox://add?url=…     → magnet o enlace web (para usar desde un Atajo en el menú Compartir)
    /// tbox://add?name=…&torrent=… → archivos .torrent que manda la extensión de Compartir
    func handle(url: URL) {
        if url.scheme?.lowercased() == "magnet" {
            openAdd(text: url.absoluteString)
        } else if url.isFileURL, url.pathExtension.lowercased() == "torrent" {
            // Se copia de inmediato: el permiso del sistema sobre el archivo original es temporal.
            Diagnostics.log("FILE open-in: received")
            do {
                openAdd(files: [try IncomingFiles.adopt(url)])
            } catch {
                Diagnostics.log("FILE open-in: \(error.localizedDescription)")
                incomingFileError = "\(url.lastPathComponent): \(error.localizedDescription)"
                openAdd()
            }
        } else if url.scheme?.lowercased() == "tbox", case let shared = IncomingFiles.payloads(in: url), !shared.isEmpty {
            // Archivos .torrent que manda la extensión de Compartir dentro del enlace.
            let saved = shared.compactMap { try? IncomingFiles.store($0.data, name: $0.name) }
            Diagnostics.log("FILE share: \(saved.count)/\(shared.count)")
            openAdd(files: saved)
        } else if url.scheme?.lowercased() == "tbox",
                  let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "url" || $0.name == "link" || $0.name == "text" })?.value {
            openAdd(text: value.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
