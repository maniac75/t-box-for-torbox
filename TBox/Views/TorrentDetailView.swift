import SwiftUI
import QuickLook

struct TorrentDetailView: View {
    @AppStorage("library.cleanTitles") private var cleanTitles = true
    let ref: ItemRef

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var selectedFile: TorrentFile?
    @State private var working = false
    @State private var workingText: String?
    @State private var previewTask: Task<Void, Never>?
    @State private var playing: IdentifiedURL?
    @State private var shareURL: IdentifiedURL?
    @State private var toast: String?
    @State private var confirmDelete = false
    @State private var failure: ActionFailure?
    @State private var readding = false
    @State private var readdError: String?
    @State private var previewURL: URL?
    @State private var airlockBusy = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var airlockError: String?
    @State private var editingTags = false
    @State private var reporting = false
    /// Envío a otro servicio que espera confirmación, y la pantalla de envíos abierta después.
    @State private var pendingTransfer: PendingTransfer?
    @State private var showTransfers = false
    @State private var castRequest: CastRequest?
    @State private var streamRequest: StreamRequest?
    /// Envío a Pixeldrain que espera a que el usuario pegue su API key.
    @State private var needsPixeldrainKey: PendingTransfer?
    @State private var pixeldrainKeyText = ""
    @State private var keyRejected = false
    /// Envío a Google Drive u OneDrive que espera a que la persona entre en su cuenta.
    @State private var signingIn: PendingTransfer?
    /// El mismo envío, con el permiso ya listo: se confirma cuando se cierra la hoja de entrada.
    @State private var signedIn: PendingTransfer?
    /// Modo "elegir archivos": se marcan varios y se bajan juntos.
    @State private var picking = false
    @State private var picked = Set<Int>()

    /// Tamaño máximo para "Ver": la vista previa baja el archivo completo a una carpeta temporal.
    private static let previewLimit: Int64 = 150 * 1024 * 1024

    var body: some View {
        Group {
            if let t = state.item(ref) {
                content(t)
            } else {
                ContentUnavailableView("No encontrado", systemImage: "questionmark.folder")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        #if DEBUG
        .onAppear {
            // Modo demostración: deja la pantalla en el estado que pide la captura.
            guard Demo.isOn, let t = state.item(ref) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                switch Demo.screen {
                case "file-menu": selectedFile = t.sortedFiles.first { $0.isVideo } ?? t.files.first
                case "pick":
                    picking = true
                    picked = Set(t.files.prefix(3).map(\.id))
                case "tags": editingTags = true
                case "report": reporting = true
                case "cast":
                    if let url = URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4") {
                        castRequest = CastRequest(url: url, title: "Big Buck Bunny.mp4", fileName: "Big Buck Bunny.mp4")
                    }
                default: break
                }
            }
        }
        #endif
        .overlay {
            if working {
                VStack(spacing: 12) {
                    ProgressView(workingText ?? L("Pidiendo enlace a TorBox…"))
                    if previewTask != nil {
                        Button("Cancelar") { previewTask?.cancel() }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, picking ? 84 : 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .fullScreenCover(item: $playing) { item in PlayerHost(item: item) }
        .quickLookPreview($previewURL)
        .sheet(item: $shareURL) { item in
            ShareSheet(items: [item.url])
        }
    }

    @ViewBuilder
    private func content(_ t: Torrent) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    let clean = CleanTitle.cached(t.name)
                    Text(cleanTitles ? clean : t.name).font(.headline).textSelection(.enabled)
                    if cleanTitles && clean != t.name {
                        Text(t.name).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                HStack { StateBadge(torrent: t); Spacer(); Text(Fmt.bytes(t.size)).foregroundStyle(.secondary) }
                if t.isInProgress {
                    ProgressView(value: min(max(t.progress, 0), 1))
                    if !t.isPreparing {
                        LabeledContent("Velocidad", value: "↓ \(Fmt.speed(t.shownSpeed))  ↑ \(Fmt.speed(t.uploadSpeed))")
                        if let eta = Fmt.eta(t.timeLeft) { LabeledContent("Tiempo restante", value: eta) }
                        if let s = t.seeds, let p = t.peers { LabeledContent("Seeds / peers", value: "\(s) / \(p)") }
                    }
                }
                if let end = t.seedingEnd() {
                    LabeledContent("Deja de sembrar", value: end.formatted(date: .abbreviated, time: .shortened))
                }
            }

            if t.isReady {
                Section {
                    Toggle(isOn: Binding(get: { t.airlocked }, set: { on in
                        airlockBusy = true
                        Task {
                            airlockError = await state.setAirlock(t, on: on)
                            airlockBusy = false
                        }
                    })) {
                        Label("Guardar en AirLock", systemImage: t.airlocked ? "lock.fill" : "lock.open")
                    }
                    .disabled(airlockBusy || state.user?.isFree == true)
                    if let e = airlockError {
                        Text(e).font(.caption).foregroundStyle(.red)
                    }
                    Button { editingTags = true } label: {
                        HStack {
                            Label("Etiquetas", systemImage: "tag")
                            Spacer()
                            Text(t.tags.isEmpty ? L("Ninguna") : t.tags.joined(separator: ", "))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .tint(.primary)
                } footer: {
                    Text(state.user?.isFree == true
                         ? L("AirLock requiere un plan pagado de TorBox.")
                         : L("TorBox no borra lo que está en AirLock en la limpieza de 30 días sin uso. Cuenta para el espacio de AirLock de tu plan."))
                }

                Section {
                    ForEach(t.sortedFiles) { f in
                        Button {
                            if picking { toggle(f) } else { selectedFile = f }
                        } label: {
                            HStack(spacing: 12) {
                                if picking {
                                    Image(systemName: picked.contains(f.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(picked.contains(f.id) ? Brand.accent : Color.secondary)
                                }
                                FileRow(file: f)
                            }
                        }
                        .tint(.primary)
                    }
                } header: {
                    HStack {
                        Text(String(format: L("Archivos (%d)"), t.files.count))
                        Spacer()
                        if t.files.count > 1 {
                            Button(picking ? L("Terminar") : L("Elegir")) {
                                withAnimation {
                                    picking.toggle()
                                    picked.removeAll()
                                }
                            }
                            .font(.caption)
                        }
                    }
                } footer: {
                    if t.files.count > 1 && !picking {
                        Text("Toca un archivo para ver qué hacer con él, o «Elegir» para bajar varios de una vez.")
                    }
                }
            } else if t.isExpired {
                Section {
                    Label("TorBox ya no tiene los archivos de esta descarga: los borró por falta de uso y dejó solo la ficha.",
                          systemImage: "clock.badge.xmark")
                        .foregroundStyle(.orange)
                    if readdSource(t) != nil {
                        Button { Task { await readd(t) } } label: {
                            HStack {
                                Label("Agregar de nuevo", systemImage: "arrow.clockwise")
                                if readding { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(readding)
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Eliminar de TorBox", systemImage: "trash")
                    }
                    if let readdError {
                        Text(readdError).font(.caption).foregroundStyle(.red)
                    }
                } footer: {
                    Text("«Agregar de nuevo» le pide a TorBox que la baje otra vez desde el enlace original. Lo que guardas en AirLock no vence.")
                }
            } else {
                Section {
                    if let err = t.failureText {
                        Label(err, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    } else {
                        Text("Los archivos estarán disponibles cuando TorBox termine de descargar.")
                            .foregroundStyle(.secondary).font(.footnote)
                    }
                } footer: {
                    if t.failureText != nil {
                        Text("TorBox no pudo bajar esto. Puedes borrarlo y volver a agregarlo más tarde.")
                    }
                }
            }
        }
        .refreshable { await state.refresh() }
        .safeAreaInset(edge: .bottom) {
            if picking { pickBar(t) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { state.toggleFavorite(t) } label: {
                    Image(systemName: state.isFavorite(t) ? "star.fill" : "star")
                        .foregroundStyle(state.isFavorite(t) ? Color.yellow : Color.accentColor)
                }
                .accessibilityLabel(state.isFavorite(t) ? L("Quitar de favoritos") : L("Agregar a favoritos"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if t.isReady && t.files.count > 1 {
                        Button { Task { await downloadZip(t) } } label: {
                            Label("Descargar todo (.zip)", systemImage: "doc.zipper")
                        }
                    }
                    if TorrentOperation.reannounce.applies(to: t) {
                        Button { control(.reannounce, t) } label: {
                            Label("Buscar más peers", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    if TorrentOperation.resume.applies(to: t) {
                        Button { control(.resume, t) } label: { Label("Reanudar", systemImage: "play.fill") }
                    }
                    if TorrentOperation.stopSeeding.applies(to: t) {
                        Button { control(.stopSeeding, t) } label: {
                            Label("Dejar de sembrar", systemImage: "stop.circle")
                        }
                    }
                    if t.isReady {
                        Button { newName = t.name; renaming = true } label: {
                            Label("Renombrar", systemImage: "pencil")
                        }
                        Button { editingTags = true } label: {
                            Label("Etiquetas", systemImage: "tag")
                        }
                    }
                    if t.kind == .torrent, let hash = t.hash, let magnet = MagnetLink.build(hash: hash, name: t.name) {
                        Button { UIPasteboard.general.string = magnet; flash(L("Magnet copiado")) } label: {
                            Label("Copiar magnet", systemImage: "link")
                        }
                        if let url = URL(string: magnet) {
                            Button { shareURL = IdentifiedURL(url: url) } label: {
                                Label("Compartir magnet…", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                    if let hash = t.hash {
                        Button { UIPasteboard.general.string = hash; flash(L("Hash copiado")) } label: {
                            Label("Copiar hash", systemImage: "number")
                        }
                    }
                    if t.kind == .torrent {
                        Button { Task { await saveTorrentFile(t) } } label: {
                            Label("Guardar archivo .torrent…", systemImage: "doc.badge.arrow.up")
                        }
                    }
                    if t.isReady && t.downloadPresent && !t.files.isEmpty {
                        // Un solo archivo se manda tal cual; varios van juntos en un .zip.
                        let only = t.files.count == 1 ? t.files.first : nil
                        Menu {
                            Button(String(format: L("Enviar a %@"), "Gofile")) {
                                askTransfer(PendingTransfer(service: .gofile, file: only, name: only?.displayName ?? t.name))
                            }
                            if TransferService.onefichier.accepts(size: t.size) {
                                Button(String(format: L("Enviar a %@"), "1fichier")) {
                                    askTransfer(PendingTransfer(service: .onefichier, file: only, name: only?.displayName ?? t.name))
                                }
                            }
                            Button(String(format: L("Enviar a %@"), "Pixeldrain")) {
                                askTransfer(PendingTransfer(service: .pixeldrain, file: only, name: only?.displayName ?? t.name))
                            }
                            Divider()
                            ForEach([TransferService.googledrive, .onedrive]) { service in
                                Button(String(format: L("Enviar a %@"), service.title)) {
                                    askTransfer(PendingTransfer(service: service, file: only, name: only?.displayName ?? t.name))
                                }
                            }
                        } label: {
                            Label("Enviar a otro servicio", systemImage: "paperplane")
                        }
                    }
                    Divider()
                    Button { reporting = true } label: {
                        Label("Reportar un problema", systemImage: "exclamationmark.bubble")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Eliminar de TorBox", systemImage: "trash")
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(Text("Más acciones"))
            }
        }
        .sheet(isPresented: $showTransfers) {
            NavigationStack {
                TransfersView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { showTransfers = false } }
                    }
            }
        }
        .confirmationDialog(pendingTransfer.map { String(format: L("¿Enviar a %@?"), $0.service.title) } ?? "",
                            isPresented: Binding(get: { pendingTransfer != nil },
                                                 set: { if !$0 { pendingTransfer = nil } }),
                            titleVisibility: .visible, presenting: pendingTransfer) { p in
            Button(String(format: L("Enviar a %@"), p.service.title)) { Task { await startTransfer(p, t) } }
        } message: { p in
            Text(String(format: p.service.confirmation, p.name, p.service.title))
        }
        .fullScreenCover(item: $signingIn, onDismiss: {
            pendingTransfer = signedIn
            signedIn = nil
        }) { p in
            CloudSignInView(service: p.service) { signedIn = p }
        }
        .alert("API key de Pixeldrain", isPresented: Binding(get: { needsPixeldrainKey != nil },
                                                               set: { if !$0 { needsPixeldrainKey = nil } })) {
            SecureField("API key", text: $pixeldrainKeyText)
            Button("Guardar") {
                let key = pixeldrainKeyText
                pixeldrainKeyText = ""
                if let p = needsPixeldrainKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Task { await addKey(key, then: p) }
                }
                needsPixeldrainKey = nil
            }
            Button("Cancelar", role: .cancel) { pixeldrainKeyText = ""; keyRejected = false }
        } message: {
            if keyRejected {
                Text(Self.rejected(.pixeldrain))
            } else {
                Text("Pixeldrain solo recibe archivos en una cuenta. Crea una API key en pixeldrain.com/user/api_keys y pégala aquí. T-Box la comprueba, la guarda en el llavero del iPhone y la manda a TorBox solo al enviar un archivo.")
            }
        }
        .sheet(item: $castRequest) { request in CastView(request: request) }
        .sheet(item: $streamRequest) { request in
            // El video convertido es HLS: el reproductor y el Chromecast lo reciben como lista .m3u8.
            StreamView(request: request,
                       onPlay: { url in playing = IdentifiedURL(url: url, key: "stream-\(request.id)") },
                       onCast: { url in castRequest = CastRequest(url: url, title: request.file.displayName, fileName: "stream.m3u8") })
        }
        .sheet(item: $selectedFile) { f in
            FileActionsSheet(file: f, canTransfer: t.downloadPresent, canStream: state.user?.isPro == true) { action in perform(action, t, f) }
        }
        .sheet(isPresented: $editingTags) {
            TagEditor(item: t)
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(item: t) { flash(L("Reporte enviado a TorBox")) }
        }
        .alert("Renombrar", isPresented: $renaming) {
            TextField("Nombre", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Guardar") {
                let name = newName
                guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    flash(L("El nombre no puede quedar vacío"))
                    return
                }
                Task { if let e = await state.rename(t, to: name) { flash(e) } else { flash(L("Renombrado")) } }
            }
        } message: {
            Text("Cambia el nombre en tu cuenta de TorBox.")
        }
        .confirmationDialog("¿Eliminar de TorBox?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                Task {
                    if let reason = await state.delete(t) {
                        failure = await .afterDialog(L("No se pudo eliminar"), reason)
                    } else {
                        dismiss()
                    }
                }
            }
        }
        .failureAlert($failure)
    }

    // MARK: Elegir varios archivos

    private func toggle(_ f: TorrentFile) {
        if picked.contains(f.id) { picked.remove(f.id) } else { picked.insert(f.id) }
    }

    private func pickBar(_ t: Torrent) -> some View {
        let chosen = t.files.filter { picked.contains($0.id) }
        let size = chosen.reduce(Int64(0)) { $0 + $1.size }
        let all = picked.count == t.files.count
        return HStack(spacing: 12) {
            Button(all ? L("Ninguno") : L("Todos")) {
                picked = all ? [] : Set(t.files.map(\.id))
            }
            .buttonStyle(.bordered)
            Button {
                downloadPicked(t, chosen)
            } label: {
                Text(chosen.isEmpty ? L("Elige archivos")
                     : String(format: L("Descargar %d · %@"), chosen.count, Fmt.bytes(size)))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(chosen.isEmpty || working)
        }
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    /// Encola los archivos elegidos. El enlace de cada uno se pide cuando le toca su turno,
    /// así una demora de TorBox con uno no frena a los demás.
    private func downloadPicked(_ t: Torrent, _ files: [TorrentFile]) {
        for f in files {
            downloads.start(source: DownloadSource(kind: t.kind, itemID: t.id, fileID: f.id, zip: false),
                            filename: f.displayName, size: f.size)
        }
        withAnimation {
            picking = false
            picked.removeAll()
        }
        flash(String(format: L("%d descargas iniciadas"), files.count))
    }

    // MARK: Acciones de un archivo

    private func perform(_ action: FileAction, _ t: Torrent, _ f: TorrentFile) {
        let source = DownloadSource(kind: t.kind, itemID: t.id, fileID: f.id, zip: false)
        switch action {
        case .preview:
            preview(t, f)
        case .play:
            run(t, f) { url in
                playing = IdentifiedURL(url: url, key: "\(t.kind.rawValue)-\(t.id)-\(f.id)",
                                        title: f.displayName, engine: !f.isNativelyPlayable)
            }
        case .cast:
            run(t, f) { url in castRequest = CastRequest(url: url, title: f.displayName, fileName: f.name) }
        case .stream:
            streamRequest = StreamRequest(kind: t.kind, itemID: t.id, file: f)
        case .infuse:
            run(t, f) { url in openExternal(.infuse, url, f) }
        case .vlc:
            run(t, f) { url in openExternal(.vlc, url, f) }
        case .vidhub:
            run(t, f) { url in openExternal(.vidhub, url, f) }
        case .outplayer:
            run(t, f) { url in openExternal(.outplayer, url, f) }
        case .photos:
            run(t, f) { url in
                downloads.start(url: url, filename: f.displayName, saveToPhotos: true, source: source, size: f.size)
                flash(L("Bajando a Fotos…"))
            }
        case .files:
            run(t, f) { url in
                downloads.start(url: url, filename: f.displayName, source: source, size: f.size)
                flash(L("Descarga iniciada"))
            }
        case .copyLink:
            run(t, f) { url in
                UIPasteboard.general.string = url.absoluteString
                flash(L("Enlace copiado (válido ~3 h)"))
            }
        case .shareLink:
            run(t, f) { url in shareURL = IdentifiedURL(url: url) }
        case .gofile:
            askTransfer(PendingTransfer(service: .gofile, file: f, name: f.displayName))
        case .onefichier:
            askTransfer(PendingTransfer(service: .onefichier, file: f, name: f.displayName))
        case .pixeldrain:
            askTransfer(PendingTransfer(service: .pixeldrain, file: f, name: f.displayName))
        case .googledrive:
            askTransfer(PendingTransfer(service: .googledrive, file: f, name: f.displayName))
        case .onedrive:
            askTransfer(PendingTransfer(service: .onedrive, file: f, name: f.displayName))
        }
    }

    /// Pide confirmar un envío. Si falta la API key o el permiso de la cuenta, primero lo pide.
    private func askTransfer(_ p: PendingTransfer) {
        if p.service.needsKey && ServiceKey.value(for: p.service) == nil {
            needsPixeldrainKey = p
        } else if p.service.signInProvider != nil && CloudAccess.pass(for: p.service) == nil {
            signingIn = p
        } else {
            pendingTransfer = p
        }
    }

    /// Comprueba la API key nueva y sigue con el envío, salvo que el servicio la rechace o el llavero no la guarde.
    private func addKey(_ key: String, then p: PendingTransfer) async {
        flash(L("Comprobando…"))
        keyRejected = await ServiceKey.saveChecked(key, for: p.service) == .rejected
        // Rechazada: se vuelve a pedir, explicando por qué.
        if keyRejected { needsPixeldrainKey = p; return }
        // Aceptada, pero el llavero no la guardó: el envío saldría sin llave.
        guard ServiceKey.value(for: p.service) == key.trimmingCharacters(in: .whitespacesAndNewlines) else {
            withAnimation { toast = nil }
            Toaster.shared.show(L("El iPhone no pudo guardar la API key. Inténtalo de nuevo."), isError: true)
            return
        }
        pendingTransfer = p
    }

    private static func rejected(_ service: TransferService) -> String {
        String(format: L("%@ no acepta esa API key, así que no se guardó. Revisa que la copiaste completa."), service.title)
    }

    /// Pide el envío a TorBox y abre la pantalla donde se ve su avance.
    /// De dónde volver a pedir una descarga vencida: el magnet (por su hash) o el enlace original.
    private func readdSource(_ t: Torrent) -> String? {
        if t.kind == .torrent { return t.hash.flatMap { MagnetLink.build(hash: $0, name: t.name) } }
        return t.originalURL.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func readd(_ t: Torrent) async {
        guard let source = readdSource(t) else { return }
        readding = true
        readdError = nil
        do {
            let r: CreateResult
            if t.kind == .torrent {
                r = try await state.api.addMagnet(source, onlyIfCached: false)
            } else {
                r = try await state.api.addWebDownload(link: source, password: nil, name: nil, onlyIfCached: false)
            }
            await state.refresh()
            flash(r.queuedID != nil && r.itemID == nil ? L("En cola de TorBox: no hay cupos libres ahora")
                                                       : L("TorBox la está bajando de nuevo"))
        } catch {
            readdError = error.localizedDescription
        }
        readding = false
    }

    private func startTransfer(_ p: PendingTransfer, _ t: Torrent) async {
        let pass = CloudAccess.pass(for: p.service)
        // Venció mientras la confirmación estaba abierta.
        if p.service.signInProvider != nil && pass == nil { signingIn = p; return }
        do {
            _ = try await state.api.startTransfer(p.service, kind: t.kind, id: t.id, fileID: p.file?.id,
                                                  key: ServiceKey.value(for: p.service) ?? pass?.token)
            showTransfers = true
        } catch {
            flash(error.localizedDescription)
        }
    }

    /// Vista previa (PDF, imágenes, documentos, audio): baja el archivo a una carpeta temporal y lo abre.
    /// Solo para archivos chicos, y se puede cancelar.
    private func preview(_ t: Torrent, _ f: TorrentFile) {
        guard f.size <= Self.previewLimit else {
            flash(L("Muy grande para verlo sin guardar. Descárgalo a Archivos."))
            return
        }
        previewTask = Task {
            working = true
            workingText = L("Preparando vista previa…")
            defer { working = false; workingText = nil; previewTask = nil }
            do {
                let remote = try await state.api.downloadLink(t.kind, id: t.id, fileID: f.id)
                let (tmp, response) = try await URLSession.shared.download(from: remote)
                if Task.isCancelled { return }
                // Con otra respuesta, lo que llegó es una página de error y no el archivo.
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(status) else {
                    Diagnostics.log("PREVIEW HTTP \(status)")
                    flash(L("No se pudo descargar") + ". " + String(format: L("Error HTTP %d."), status))
                    return
                }
                let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("preview", isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dest = dir.appendingPathComponent(f.displayName)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                previewURL = dest
            } catch {
                if !TorBoxAPI.isCancellation(error) { flash(error.localizedDescription) }
            }
        }
    }

    private func run(_ t: Torrent, _ f: TorrentFile, _ then: @escaping (URL) -> Void) {
        Task {
            working = true
            defer { working = false }
            let began = Date()
            do {
                let url = try await state.api.downloadLink(t.kind, id: t.id, fileID: f.id)
                // La hoja de acciones se está cerrando: se espera a que termine antes de abrir algo encima.
                let wait = 0.55 - Date().timeIntervalSince(began)
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                then(url)
            } catch {
                flash(error.localizedDescription)
            }
        }
    }

    /// Busca más peers, reanuda el torrent o deja de sembrarlo, y avisa cómo resultó.
    private func control(_ operation: TorrentOperation, _ t: Torrent) {
        Task {
            if let error = await state.run(operation, on: t) {
                Toaster.shared.show(L("Error"), detail: error, isError: true)
                return
            }
            switch operation {
            case .reannounce: flash(L("Buscando más peers"))
            case .resume: flash(L("Reanudado"))
            case .stopSeeding: flash(L("Dejó de sembrar"))
            }
        }
    }

    private func downloadZip(_ t: Torrent) async {
        working = true
        defer { working = false }
        do {
            let url = try await state.api.downloadLink(t.kind, id: t.id, fileID: nil, zip: true)
            downloads.start(url: url, filename: t.name + ".zip",
                            source: DownloadSource(kind: t.kind, itemID: t.id, fileID: nil, zip: true), size: t.size)
            flash(L("Descarga iniciada"))
        } catch { flash(error.localizedDescription) }
    }

    private func openExternal(_ player: ExternalPlayer, _ url: URL, _ file: TorrentFile) {
        guard let target = player.link(to: url, filename: file.displayName) else { return }
        openURL(target) { accepted in
            if !accepted { flash(L("Esa app no está instalada")) }
        }
    }

    /// Pide a TorBox el .torrent y abre la hoja de compartir para guardarlo en Archivos o mandarlo a otra app.
    private func saveTorrentFile(_ t: Torrent) async {
        working = true
        defer { working = false }
        do {
            let magnet = t.hash.flatMap { MagnetLink.build(hash: $0, name: t.name) }
            let data = try await state.api.torrentFile(id: t.id, magnet: magnet)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("torrent-files", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(TorrentFileCheck.fileName(for: t.name))
            try data.write(to: url, options: .atomic)
            shareURL = IdentifiedURL(url: url)
        } catch {
            flash(L("TorBox no entregó el archivo .torrent de esta descarga."))
        }
    }

    private func flash(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation { if toast == text { toast = nil } }
        }
    }
}

// MARK: - Acciones de un archivo

/// Lo que se puede hacer con un archivo que está en TorBox.
enum FileAction: String, Hashable {
    case play, stream, cast, infuse, vlc, vidhub, outplayer, preview, photos, files, copyLink, shareLink, gofile, onefichier, pixeldrain, googledrive, onedrive

    var title: String {
        switch self {
        case .play: return L("Reproducir aquí")
        case .stream: return L("Streaming de TorBox (Pro)")
        case .cast: return L("Enviar a Chromecast")
        case .infuse: return L("Abrir en Infuse")
        case .vlc: return L("Abrir en VLC")
        case .vidhub: return L("Abrir en VidHub")
        case .outplayer: return L("Abrir en Outplayer")
        case .preview: return L("Ver")
        case .photos: return L("Guardar en Fotos")
        case .files: return L("Descargar a Archivos")
        case .copyLink: return L("Copiar enlace")
        case .shareLink: return L("Compartir enlace…")
        case .gofile: return String(format: L("Enviar a %@"), "Gofile")
        case .onefichier: return String(format: L("Enviar a %@"), "1fichier")
        case .pixeldrain: return String(format: L("Enviar a %@"), "Pixeldrain")
        case .googledrive: return String(format: L("Enviar a %@"), "Google Drive")
        case .onedrive: return String(format: L("Enviar a %@"), "OneDrive")
        }
    }

    var icon: String {
        switch self {
        case .play: return "play.fill"
        case .stream: return "wand.and.stars"
        case .cast: return "tv"
        case .infuse, .vlc, .vidhub, .outplayer: return "arrow.up.forward.app"
        case .preview: return "eye"
        case .photos: return "photo.on.rectangle"
        case .files: return "arrow.down.circle"
        case .copyLink: return "link"
        case .shareLink: return "square.and.arrow.up"
        case .gofile, .onefichier, .pixeldrain: return "paperplane"
        case .googledrive, .onedrive: return "cloud"
        }
    }

    /// Reproductores que sirven para este archivo, con el preferido primero. `external`: las otras apps a la vista.
    static func players(for file: TorrentFile, preferred: String, external: [ExternalPlayer], pro: Bool = false) -> [FileAction] {
        var list: [FileAction] = []
        // Lo que el reproductor de Apple no abre (MKV, AVI, FLAC…) se ve aquí con el motor propio.
        if file.isNativelyPlayable || file.isVideo || file.isAudio { list.append(.play) }
        if file.isVideo || file.isNativelyPlayable { list += external.compactMap { FileAction(rawValue: $0.rawValue) } }
        if let first = preferred == "builtin" ? .play : FileAction(rawValue: preferred), let i = list.firstIndex(of: first) {
            list.remove(at: i)
            list.insert(first, at: 0)
        }
        if file.isVideo || file.isAudio || file.isNativelyPlayable { list.append(.cast) }
        // TorBox convierte el video: sirve para lo que el reproductor del iPhone o el Chromecast no abren.
        if pro, file.isVideo { list.append(.stream) }
        return list
    }
}

extension ExternalPlayer {
    /// Las apps de video que están en este iPhone, según iOS.
    @MainActor static var installed: Set<ExternalPlayer> {
        #if DEBUG
        if Demo.isOn, let players = Demo.players { return players }
        #endif
        return Set(allCases.filter { player in player.probe.map { UIApplication.shared.canOpenURL($0) } ?? false })
    }
}

/// Hoja con las acciones de un archivo, agrupadas y con íconos. El reproductor preferido va primero.
struct FileActionsSheet: View {
    let file: TorrentFile
    /// Falso cuando TorBox ya no guarda la descarga (venció): no tiene qué subir.
    var canTransfer = true
    /// La cuenta tiene plan Pro: se ofrece el streaming convertido de TorBox.
    var canStream = false
    let onPick: (FileAction) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("player.preferred") private var preferred = "builtin"
    @AppStorage("player.hidden") private var hiddenPlayers = ""

    var body: some View {
        let players = FileAction.players(for: file, preferred: preferred,
                                         external: ExternalPlayer.visible(installed: ExternalPlayer.installed, hidden: hiddenPlayers),
                                         pro: canStream)
        NavigationStack {
            List {
                Section {
                    FileRow(file: file)
                }
                if !players.isEmpty {
                    Section("Reproducir") {
                        ForEach(players, id: \.self) { action in row(action) }
                    }
                }
                Section("Guardar en el iPhone") {
                    row(.files)
                    if file.canSaveToPhotos { row(.photos) }
                }
                if !file.isVideo {
                    Section("Ver sin guardar") {
                        row(.preview)
                    }
                }
                Section {
                    row(.copyLink)
                    row(.shareLink)
                } header: {
                    Text("Enlace")
                } footer: {
                    Text("El enlace de TorBox dura unas 3 horas.")
                }
                Section {
                    if canTransfer {
                        row(.gofile)
                        if TransferService.onefichier.accepts(size: file.size) { row(.onefichier) }
                        row(.pixeldrain)
                    }
                } header: {
                    Text("Enlace que no vence tan pronto")
                } footer: {
                    if canTransfer {
                        Text("TorBox sube el archivo a ese servicio y te da un enlace para compartir. Gofile y 1fichier no piden cuenta; Pixeldrain pide la API key de la tuya.")
                    } else {
                        Text("TorBox ya no tiene este archivo guardado, así que no puede enviarlo a otro servicio. Agrega la descarga de nuevo.")
                    }
                }
                if canTransfer {
                    Section {
                        row(.googledrive)
                        row(.onedrive)
                    } header: {
                        Text("Subir a tu nube")
                    } footer: {
                        Text("TorBox lo sube directo a tu cuenta, sin gastar tus datos. Entras con Google o Microsoft en Safari: T-Box no ve tu contraseña.")
                    }
                }
            }
            .navigationTitle("Archivo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ action: FileAction) -> some View {
        Button {
            dismiss()
            onPick(action)
        } label: {
            Label {
                Text(action.title).foregroundStyle(Color.primary)
            } icon: {
                Image(systemName: action.icon)
            }
        }
    }
}

// MARK: - Etiquetas

/// Elegir, agregar o quitar las etiquetas de un elemento. Se guardan en la cuenta de TorBox.
struct TagEditor: View {
    let item: Torrent
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var options: [String] = []
    @State private var chosen = Set<String>()
    @State private var newTag = ""
    @State private var saving = false
    @State private var errorText: String?

    private var cleanNew: String { newTag.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Nueva etiqueta", text: $newTag)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { add() }
                        Button("Agregar") { add() }
                            .disabled(cleanNew.isEmpty)
                    }
                } footer: {
                    Text("Las etiquetas se guardan en tu cuenta de TorBox: las ves también en torbox.app y en tus otros dispositivos.")
                }
                if !options.isEmpty {
                    Section("Etiquetas") {
                        ForEach(options, id: \.self) { tag in
                            Button {
                                if chosen.contains(tag) { chosen.remove(tag) } else { chosen.insert(tag) }
                            } label: {
                                HStack {
                                    Text(tag).foregroundStyle(Color.primary)
                                    Spacer()
                                    if chosen.contains(tag) {
                                        Image(systemName: "checkmark").foregroundStyle(Brand.accent)
                                    }
                                }
                            }
                        }
                    }
                }
                if let errorText {
                    Section {
                        Text(errorText).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Etiquetas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { Task { await save() } }
                        .disabled(saving)
                }
            }
            .onAppear {
                if options.isEmpty {
                    options = state.allTags
                    for tag in item.tags where !options.contains(tag) { options.append(tag) }
                    chosen = Set(item.tags)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        let tag = cleanNew
        guard !tag.isEmpty else { return }
        // Si ya existe con otras mayúsculas, se usa la que ya está.
        let existing = options.first { $0.caseInsensitiveCompare(tag) == .orderedSame }
        if existing == nil { options.append(tag) }
        chosen.insert(existing ?? tag)
        newTag = ""
    }

    private func save() async {
        // Una etiqueta escrita sin tocar «Agregar» también cuenta.
        add()
        saving = true
        errorText = nil
        let tags = options.filter { chosen.contains($0) }
        let error = await state.setTags(item, tags)
        saving = false
        if let error { errorText = error } else { dismiss() }
    }
}

// MARK: - Piezas compartidas

struct FileRow: View {
    let file: TorrentFile

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: file.symbol)
                .foregroundStyle(file.isVideo || file.isImage || file.isAudio ? Brand.accent : Color.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.displayName).font(.subheadline).lineLimit(3)
                Text(Fmt.bytes(file.size) + (file.fileExtension.isEmpty ? "" : " · " + file.fileExtension.uppercased()))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private extension TransferService {
    /// Lo que se avisa antes de enviar (con el archivo y el servicio).
    var confirmation: String {
        switch self {
        case .gofile, .onefichier, .pixeldrain:
            return L("TorBox subirá «%@» a %@ y te dará un enlace. Cualquiera que tenga ese enlace podrá bajar el archivo.")
        case .googledrive: return L("TorBox subirá «%@» a tu %@.")
        case .onedrive: return L("TorBox subirá «%@» a tu %@. Si ya hay un archivo con ese nombre, lo reemplaza.")
        }
    }
}

/// Un archivo que se va a mandar a otro servicio, a la espera de la confirmación.
struct PendingTransfer: Identifiable {
    let service: TransferService
    /// Sin archivo se manda la descarga completa, en un .zip.
    let file: TorrentFile?
    let name: String
    var id: String { service.rawValue + "-\(file?.id ?? -1)" }
}

/// Una URL para presentar en una hoja o en el reproductor. `key` identifica el video para recordar dónde quedó.
struct IdentifiedURL: Identifiable {
    let url: URL
    var key: String? = nil
    /// Nombre que se muestra en el reproductor propio.
    var title: String = ""
    /// El archivo no lo abre el reproductor de Apple (MKV, AVI…): va al motor propio.
    var engine = false
    var id: String { url.absoluteString }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
