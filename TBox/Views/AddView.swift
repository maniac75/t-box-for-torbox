import SwiftUI
import UniformTypeIdentifiers

/// Hoja única para agregar: magnets, enlaces web y archivos .torrent en un solo lugar.
/// Cada línea se reconoce sola y va a donde corresponde (Torrents o Web).
struct AddView: View {
    let initialText: String?
    let initialFiles: [URL]

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var files: [URL] = []
    @State private var password = ""
    @State private var onlyCached = false
    @State private var sending = false
    @State private var hosters: [Hoster] = []
    @State private var entries: [AddEntry] = []
    /// Por hash (de magnet o de enlace web): si TorBox ya lo tiene guardado (true) o tendría que descargarlo (false).
    @State private var cacheInfo: [String: Bool] = [:]
    @FocusState private var editorFocused: Bool

    /// Lo que falló al recibir un archivo: se muestra tal cual lo entrega el iPhone.
    @State private var fileError: String?

    private var parsed: (links: [ParsedLink], ignored: [String]) { LinkParser.parse(text) }
    private var pendingCount: Int { parsed.links.count + files.count }
    private var hasWeb: Bool { parsed.links.contains { $0.kind == .web } }
    /// Hashes de los magnets pegados, sin repetir y en orden estable (identifica la consulta de caché).
    private var magnetHashes: [String] {
        Array(Set(parsed.links.filter { $0.kind == .magnet }.compactMap { MagnetHash.extract($0.value) })).sorted()
    }

    /// Hashes de los enlaces web pegados, en orden estable.
    private var webHashes: [String] {
        Array(Set(parsed.links.filter { $0.kind == .web }.map { WebHash.make($0.value) })).sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ZStack(alignment: .topTrailing) {
                        TextField("Magnet o enlace (YouTube, Instagram, Mega…)", text: $text, axis: .vertical)
                            .lineLimit(3...8)
                            .font(.footnote.monospaced())
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($editorFocused)
                            .padding(.trailing, text.isEmpty ? 0 : 28)
                        if !text.isEmpty {
                            Button { text = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Limpiar"))
                        }
                    }
                    HStack {
                        Button {
                            if let s = UIPasteboard.general.string {
                                let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
                                text = text.isEmpty ? clean : text + "\n" + clean
                            }
                        } label: { Label("Pegar", systemImage: "doc.on.clipboard") }
                        .buttonStyle(.borderless)
                        Spacer()
                        Button {
                            editorFocused = false
                            if !TorrentFilePicker.present(onPick: { urls in take(urls) }) {
                                Diagnostics.log("FILE picker: no screen to present on")
                            }
                        } label: { Label("Archivo .torrent", systemImage: "folder") }
                            .buttonStyle(.borderless)
                    }
                } header: {
                    Text("Pega magnets o enlaces")
                } footer: {
                    Text("Uno por línea: magnets, enlaces y .torrent, mezclados si quieres.")
                }

                if !files.isEmpty {
                    Section("Archivos .torrent") {
                        ForEach(files, id: \.self) { url in
                            HStack {
                                Label(url.lastPathComponent, systemImage: "doc.fill").lineLimit(2)
                                Spacer()
                                Button(role: .destructive) { files.removeAll { $0 == url } } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel(Text("Quitar"))
                            }
                        }
                    }
                }

                if !parsed.links.isEmpty || !parsed.ignored.isEmpty {
                    Section("Detectado") {
                        ForEach(parsed.links, id: \.self) { link in
                            if link.kind == .magnet, let hash = MagnetHash.extract(link.value) {
                                NavigationLink {
                                    MagnetPreviewView(hash: hash, title: link.displayName)
                                } label: {
                                    DetectedRow(link: link, hoster: nil, cache: cacheState(for: link))
                                }
                                .accessibilityHint(Text("Muestra los archivos y el tamaño antes de agregarlo."))
                            } else {
                                DetectedRow(link: link, hoster: hoster(for: link), cache: cacheState(for: link))
                            }
                        }
                        ForEach(parsed.ignored, id: \.self) { token in
                            Label {
                                Text(L("No reconocido: ") + token).lineLimit(2)
                            } icon: {
                                Image(systemName: "questionmark.circle").foregroundStyle(.orange)
                            }
                            .font(.footnote)
                        }
                    }
                }

                if !entries.isEmpty {
                    Section {
                        ForEach(entries) { entry in
                            EntryRow(entry: entry, live: entry.ref.flatMap { state.item($0) }) { item, toPhotos in
                                Task { await download(item, toPhotos: toPhotos) }
                            }
                        }
                    } header: {
                        HStack {
                            Text("Resultado")
                            Spacer()
                            Button("Limpiar") { entries.removeAll() }.font(.caption)
                        }
                    }
                }

                Section {
                    if hasWeb {
                        TextField("Contraseña del enlace (opcional)", text: $password)
                            .textContentType(nil)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Toggle("Solo si ya está en caché", isOn: $onlyCached)
                } footer: {
                    Text("Con “solo si ya está en caché”, TorBox no agrega lo que tendría que descargar desde cero.")
                }

                Section {
                    NavigationLink("Ver sitios compatibles") { HostersView(hosters: hosters) }
                        .disabled(hosters.isEmpty)
                }
            }
            .navigationTitle("Agregar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) { submitBar }
            .alert("No se pudo abrir el archivo", isPresented: Binding(get: { fileError != nil },
                                                                     set: { if !$0 { fileError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fileError ?? "")
            }
            .onAppear {
                if let initialText, text.isEmpty { text = initialText }
                for file in initialFiles where !files.contains(file) { files.append(file) }
                if let problem = state.incomingFileError { fileError = problem; state.incomingFileError = nil }
                if initialText == nil && initialFiles.isEmpty { editorFocused = true }
            }
            .task { hosters = (try? await state.api.hosters()) ?? [] }
            .task(id: magnetHashes) { await checkCache() }
            .task(id: webHashes) { await checkWebCache() }
        }
    }

    /// Botón grande abajo: sube con el teclado y queda junto a lo que pegaste.
    private var submitBar: some View {
        Button {
            Task { await submit() }
        } label: {
            HStack(spacing: 8) {
                if sending { ProgressView().tint(.black) }
                Text(sending ? L("Enviando…")
                     : pendingCount > 1 ? String(format: L("Agregar %d"), pendingCount) : L("Agregar"))
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(pendingCount == 0 || sending)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func hoster(for link: ParsedLink) -> Hoster? {
        guard link.kind == .web, let host = URL(string: link.value)?.host else { return nil }
        return hosters.first { $0.matches(host: host) }
    }

    /// Lo que se sabe de un magnet antes de agregarlo: si ya está en la biblioteca o guardado en TorBox.
    private func cacheState(for link: ParsedLink) -> DetectedRow.Cache {
        if link.kind == .web {
            let hash = WebHash.make(link.value)
            if state.webDownloads.contains(where: { $0.hash?.lowercased() == hash && $0.downloadPresent }) { return .inLibrary }
            return cacheInfo[hash] == true ? .cached : .unknown
        }
        guard link.kind == .magnet, let hash = MagnetHash.extract(link.value) else { return .unknown }
        if state.torrents.contains(where: { $0.hash?.lowercased() == hash }) { return .inLibrary }
        switch cacheInfo[hash] {
        case .some(true): return .cached
        case .some(false): return .notCached
        case .none: return .unknown
        }
    }

    /// Pregunta a TorBox por los magnets que aún no se han consultado. Espera un momento por si se sigue
    /// pegando o escribiendo; si la consulta falla no se muestra nada (agregar funciona igual).
    private func checkCache() async {
        let missing = magnetHashes.filter { cacheInfo[$0] == nil }
        guard !missing.isEmpty else { return }
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard !Task.isCancelled, let cached = try? await state.api.cachedHashes(missing) else { return }
        for hash in missing { cacheInfo[hash] = cached.contains(hash) }
    }

    /// Lo mismo para los enlaces web: TorBox los reconoce por el MD5 del enlace.
    private func checkWebCache() async {
        let missing = webHashes.filter { cacheInfo[$0] == nil }
        guard !missing.isEmpty else { return }
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard !Task.isCancelled, let cached = try? await state.api.cachedWebHashes(missing) else { return }
        for hash in missing { cacheInfo[hash] = cached.contains(hash) }
    }

    // MARK: Envío

    private func submit() async {
        let links = parsed.links
        let ignored = parsed.ignored
        let fileQueue = files
        guard !links.isEmpty || !fileQueue.isEmpty else { return }
        sending = true
        editorFocused = false
        defer { sending = false }
        await Notifier.requestPermission()

        var failedOriginals: [String] = []
        var failedFiles: [URL] = []

        for link in links {
            let entry = AddEntry(title: link.displayName, kind: link.isTorrent ? .torrent : .web)
            entries.insert(entry, at: 0)
            do {
                let r: CreateResult
                if link.kind == .magnet {
                    r = try await state.api.addMagnet(link.value, onlyIfCached: onlyCached)
                } else if link.kind == .torrentURL {
                    r = try await state.api.addTorrentURL(link.value, onlyIfCached: onlyCached)
                } else {
                    r = try await state.api.addWebDownload(link: link.value, password: password,
                                                           name: nil, onlyIfCached: onlyCached)
                }
                update(entry.id, with: r)
            } catch {
                failedOriginals.append(link.original)
                setStatus(entry.id, .failed(error.localizedDescription))
            }
        }

        for url in fileQueue {
            let entry = AddEntry(title: url.lastPathComponent, kind: .torrent)
            entries.insert(entry, at: 0)
            do {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let r = try await state.api.addTorrentFile(data, filename: url.lastPathComponent, onlyIfCached: onlyCached)
                update(entry.id, with: r)
            } catch {
                failedFiles.append(url)
                setStatus(entry.id, .failed(error.localizedDescription))
            }
        }

        // Lo que entró bien se borra del cuadro; lo que falló queda para corregirlo.
        text = (failedOriginals + ignored).joined(separator: "\n")
        files = failedFiles
        await state.refresh()
    }

    /// Guarda una copia propia de cada archivo elegido; lo que no se pudo leer se avisa y queda en el diagnóstico.
    private func take(_ urls: [URL]) {
        var problems: [String] = []
        for url in urls {
            do {
                let copy = try IncomingFiles.adopt(url)
                if !files.contains(where: { $0.lastPathComponent == copy.lastPathComponent }) { files.append(copy) }
            } catch {
                Diagnostics.log("FILE picker \(url.pathExtension): \(error.localizedDescription)")
                problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !problems.isEmpty { fileError = problems.joined(separator: "\n") }
    }

    private func update(_ id: UUID, with r: CreateResult) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        if let itemID = r.itemID { entries[i].ref = ItemRef(kind: entries[i].kind, id: itemID) }
        if r.async {
            entries[i].status = .sentAsync
        } else if r.queuedID != nil && r.itemID == nil {
            entries[i].status = .queued
        } else {
            entries[i].status = .added(r.message)
        }
    }

    private func setStatus(_ id: UUID, _ status: AddEntry.Status) {
        if let i = entries.firstIndex(where: { $0.id == id }) { entries[i].status = status }
    }

    private func download(_ item: Torrent, toPhotos: Bool) async {
        do {
            if item.files.count == 1, let f = item.files.first {
                let url = try await state.api.downloadLink(item.kind, id: item.id, fileID: f.id)
                downloads.start(url: url, filename: f.displayName, saveToPhotos: toPhotos && f.canSaveToPhotos,
                                source: DownloadSource(kind: item.kind, itemID: item.id, fileID: f.id, zip: false))
            } else {
                let url = try await state.api.downloadLink(item.kind, id: item.id, fileID: nil, zip: true)
                downloads.start(url: url, filename: item.name + ".zip",
                                source: DownloadSource(kind: item.kind, itemID: item.id, fileID: nil, zip: true))
            }
            Toaster.shared.show(toPhotos ? L("Bajando a Fotos…") : L("Descarga iniciada"), detail: item.name)
        } catch {
            Toaster.shared.show(L("Error"), detail: error.localizedDescription)
        }
    }
}

// MARK: - Filas

struct AddEntry: Identifiable {
    enum Status {
        case sending, added(String?), queued, sentAsync, failed(String)
    }

    let id = UUID()
    let title: String
    let kind: ItemKind
    var status: Status = .sending
    var ref: ItemRef?
}

private struct DetectedRow: View {
    /// Lo que se sabe de un magnet antes de agregarlo.
    enum Cache { case unknown, inLibrary, cached, notCached }

    let link: ParsedLink
    let hoster: Hoster?
    var cache: Cache = .unknown

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: link.isTorrent ? "link.badge.plus" : "globe")
                .foregroundStyle(Brand.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.isTorrent ? link.displayName : (hoster?.name ?? link.displayName))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if link.isTorrent {
                    switch cache {
                    case .inLibrary:
                        Text("Ya está en tu biblioteca").font(.caption).foregroundStyle(.orange)
                    case .cached:
                        Text("Listo al instante: TorBox ya lo tiene guardado").font(.caption).foregroundStyle(Brand.accent)
                    case .notCached:
                        Text("TorBox tendrá que descargarlo primero").font(.caption).foregroundStyle(.secondary)
                    case .unknown:
                        Text("Torrent").font(.caption).foregroundStyle(.secondary)
                    }
                } else if cache == .inLibrary {
                    Text("Ya está en tu biblioteca").font(.caption).foregroundStyle(.orange)
                } else if cache == .cached {
                    Text("Listo al instante: TorBox ya lo tiene guardado").font(.caption).foregroundStyle(Brand.accent)
                } else if let h = hoster, !h.status {
                    Text("TorBox tiene este sitio desactivado por ahora: lo más probable es que falle.")
                        .font(.caption).foregroundStyle(.orange)
                } else if link.value != link.original {
                    Text("Enlace corregido para TorBox").font(.caption).foregroundStyle(.secondary)
                } else if let note = hoster?.note, !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                } else if hoster == nil {
                    Text("Sitio no listado: TorBox lo intentará como enlace directo.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if cache == .cached {
                Image(systemName: "bolt.fill").foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
            } else if let h = hoster {
                Image(systemName: h.status ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(h.status ? Brand.accent : .orange)
                    .accessibilityLabel(Text(h.status ? "Sitio compatible" : "Sitio desactivado"))
            } else if cache == .notCached {
                Image(systemName: "clock").foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct EntryRow: View {
    let entry: AddEntry
    let live: Torrent?
    let onDownload: (Torrent, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                statusIcon.accessibilityHidden(true)
                Text(live?.name ?? entry.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            }
            statusText
            if let t = live {
                if t.isReady {
                    HStack {
                        Button { onDownload(t, false) } label: {
                            Label("Descargar", systemImage: "arrow.down.circle")
                        }
                        if t.files.count == 1, t.files.first?.canSaveToPhotos == true {
                            Button { onDownload(t, true) } label: {
                                Label("A Fotos", systemImage: "photo.on.rectangle")
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .font(.footnote)
                } else if t.failureText == nil {
                    ProgressView(value: min(max(t.progress, 0), 1))
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var statusIcon: some View {
        switch entry.status {
        case .sending: ProgressView()
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        default:
            if live?.isReady == true {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.accent)
            } else {
                Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.blue)
            }
        }
    }

    @ViewBuilder private var statusText: some View {
        switch entry.status {
        case .sending:
            Text("Enviando…").font(.caption).foregroundStyle(.secondary)
        case .failed(let msg):
            Text(msg).font(.caption).foregroundStyle(.red)
        case .queued:
            Text("En cola de TorBox: no hay cupos libres ahora").font(.caption).foregroundStyle(.orange)
        case .sentAsync:
            Text("Enviado. Aparecerá en la lista en unos segundos.").font(.caption).foregroundStyle(.secondary)
        case .added(let msg):
            if let t = live {
                if let err = t.failureText, !t.isReady {
                    Text(err).font(.caption).foregroundStyle(.red)
                } else if t.isReady {
                    Text("Listo en TorBox").font(.caption).foregroundStyle(Brand.accent)
                } else {
                    Text(Fmt.state(t.downloadState) + " · \(Int(t.progress * 100))%"
                         + (t.downloadSpeed > 0 ? " · ↓ " + Fmt.speed(t.downloadSpeed) : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(msg ?? L("Agregado")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Sitios compatibles

struct HostersView: View {
    let hosters: [Hoster]
    @State private var search = ""
    @AppStorage("hosters.showAdult") private var showAdult = false

    private var visible: [Hoster] {
        hosters.filter { showAdult || !$0.nsfw }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                || $0.domains.contains { $0.localizedCaseInsensitiveContains(search) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List(visible) { h in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.name).font(.subheadline.weight(.semibold))
                    Text(h.domains.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let note = h.note, !note.isEmpty {
                        Text(note).font(.caption2).foregroundStyle(.orange)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Image(systemName: h.status ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(h.status ? Brand.accent : .secondary)
                        .accessibilityLabel(Text(h.status ? "Sitio compatible" : "Sitio desactivado"))
                    if let limit = h.dailyLinkLimit, limit > 0 {
                        Text(String(format: L("%d/%d hoy"), h.dailyLinkUsed ?? 0, limit)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .safeAreaInset(edge: .top) {
            Toggle(isOn: $showAdult) {
                Text(String(format: L("Mostrar sitios +18 (%d)"), hosters.filter(\.nsfw).count)).font(.footnote)
            }
            .padding(.horizontal).padding(.vertical, 8)
            .background(.bar)
        }
        .searchable(text: $search, prompt: "Buscar sitio")
        .navigationTitle("Sitios compatibles")
    }
}
