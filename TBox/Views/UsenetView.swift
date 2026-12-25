import SwiftUI
import UniformTypeIdentifiers

/// Usenet de TorBox (plan Pro): lista, agregar un .nzb, pausar, borrar y bajar los archivos.
/// Va aparte de la biblioteca para no tocar lo que ya funciona con torrents y descargas web.
struct UsenetView: View {
    @EnvironmentObject private var state: AppState
    @State private var items: [Torrent] = []
    @State private var loaded = false
    @State private var failure: String?
    @State private var adding = false
    @State private var toast: String?

    var body: some View {
        List {
            if let failure {
                Section {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } footer: {
                    Text("Usenet es del plan Pro de TorBox.")
                }
            }
            if loaded && items.isEmpty && failure == nil {
                ContentUnavailableView("Sin descargas de Usenet", systemImage: "newspaper",
                                       description: Text("Agrega un archivo .nzb o el enlace a uno con el botón +."))
            }
            ForEach(items) { item in
                NavigationLink { UsenetDetailView(item: item) { await load() } } label: { row(item) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { Task { await control(item, "delete") } } label: {
                            Label("Eliminar", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading) {
                        if item.isInProgress {
                            let paused = item.downloadState.lowercased().contains("pause")
                            Button { Task { await control(item, paused ? "resume" : "pause") } } label: {
                                Label(paused ? "Reanudar" : "Pausar", systemImage: paused ? "play.fill" : "pause.fill")
                            }
                            .tint(Brand.accent)
                        }
                    }
            }
        }
        .overlay { if !loaded { ProgressView() } }
        .navigationTitle("Usenet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("Agregar"))
            }
        }
        .sheet(isPresented: $adding) {
            UsenetAddView { message in
                toast = message
                Task { await load() }
            }
        }
        .alert(toast ?? "", isPresented: Binding(get: { toast != nil }, set: { if !$0 { toast = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ item: Torrent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: item.name).lineLimit(2)
            HStack(spacing: 8) {
                StateBadge(torrent: item)
                Text(Fmt.bytes(item.size)).font(.caption).foregroundStyle(.secondary)
            }
            if item.isInProgress { ProgressView(value: min(max(item.progress, 0), 1)) }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        #if DEBUG
        if Demo.isOn { items = Array(Demo.torrents.prefix(3)); loaded = true; return }
        #endif
        do {
            items = try await state.api.usenetList()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        loaded = true
    }

    private func control(_ item: Torrent, _ operation: String) async {
        do {
            try await state.api.controlUsenet(id: item.id, operation: operation)
            await load()
        } catch {
            toast = error.localizedDescription
        }
    }
}

/// Los archivos de una descarga de Usenet.
struct UsenetDetailView: View {
    let item: Torrent
    let reload: () async -> Void

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @State private var playing: IdentifiedURL?
    @State private var message: String?
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                Text(verbatim: item.name).font(.headline).textSelection(.enabled)
                HStack { StateBadge(torrent: item); Spacer(); Text(Fmt.bytes(item.size)).foregroundStyle(.secondary) }
                if item.isInProgress { ProgressView(value: min(max(item.progress, 0), 1)) }
            }
            if item.isReady {
                Section("Archivos") {
                    ForEach(item.files) { file in
                        Menu {
                            Button { Task { await save(file) } } label: { Label("Descargar a Archivos", systemImage: "arrow.down.circle") }
                            if file.isNativelyPlayable || file.isVideo {
                                Button { Task { await play(file) } } label: { Label("Reproducir aquí", systemImage: "play.fill") }
                            }
                            Button { Task { await copy(file) } } label: { Label("Copiar enlace", systemImage: "link") }
                        } label: {
                            FileRow(file: file)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if item.files.count > 1 {
                    Section {
                        Button { Task { await saveAll() } } label: { Label("Descargar todo (.zip)", systemImage: "doc.zipper") }
                    }
                }
            }
            if let message {
                Section { Text(verbatim: message).foregroundStyle(.secondary) }
            }
            Section {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Eliminar de TorBox", systemImage: "trash") }
            }
        }
        .navigationTitle("Usenet")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $playing) { PlayerHost(item: $0) }
        .confirmationDialog("¿Eliminar de TorBox?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar", role: .destructive) {
                Task {
                    do {
                        try await state.api.controlUsenet(id: item.id, operation: "delete")
                        await reload()
                        dismiss()
                    } catch { message = error.localizedDescription }
                }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func link(_ file: TorrentFile) async -> URL? {
        do { return try await state.api.usenetLink(id: item.id, fileID: file.id) }
        catch { message = error.localizedDescription; return nil }
    }

    private func save(_ file: TorrentFile) async {
        guard let url = await link(file) else { return }
        downloads.start(url: url, filename: file.displayName)
        message = L("Descarga iniciada")
    }

    private func play(_ file: TorrentFile) async {
        guard let url = await link(file) else { return }
        playing = IdentifiedURL(url: url, key: "usenet-\(item.id)-\(file.id)",
                                title: file.displayName, engine: !file.isNativelyPlayable)
    }

    private func copy(_ file: TorrentFile) async {
        guard let url = await link(file) else { return }
        UIPasteboard.general.string = url.absoluteString
        message = L("Enlace copiado")
    }

    private func saveAll() async {
        do {
            let url = try await state.api.usenetLink(id: item.id, fileID: nil, zip: true)
            downloads.start(url: url, filename: item.name + ".zip")
            message = L("Descarga iniciada")
        } catch { message = error.localizedDescription }
    }
}

/// Agregar una descarga de Usenet: el enlace a un .nzb o el archivo.
struct UsenetAddView: View {
    let onDone: (String) -> Void

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var file: (data: Data, name: String)?
    @State private var name = ""
    @State private var password = ""
    @State private var onlyIfCached = false
    @State private var picking = false
    @State private var working = false
    @State private var failure: String?

    private var cleanLink: String { link.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canAdd: Bool { file != nil || cleanLink.lowercased().hasPrefix("http") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…/archivo.nzb", text: $link)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(file != nil)
                    Button { picking = true } label: {
                        Label(file?.name ?? L("Elegir un archivo .nzb"), systemImage: "doc.badge.plus")
                    }
                    if file != nil {
                        Button("Quitar el archivo", role: .destructive) { file = nil }
                    }
                } header: {
                    Text("Enlace o archivo")
                }
                Section {
                    TextField("Nombre (opcional)", text: $name)
                    TextField("Contraseña del archivo (opcional)", text: $password)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Solo si TorBox ya lo tiene", isOn: $onlyIfCached)
                } footer: {
                    Text("La contraseña es la que algunos .nzb piden para descomprimir, no la de tu cuenta.")
                }
                if let failure {
                    Section { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle("Agregar a Usenet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Agregar") { Task { await add() } }.disabled(!canAdd || working)
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "nzb") ?? .data, .data]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    file = (data, url.lastPathComponent)
                    failure = nil
                } else {
                    failure = L("No se pudo leer ese archivo.")
                }
            }
        }
    }

    private func add() async {
        working = true
        defer { working = false }
        do {
            let detail = try await state.api.addUsenet(link: file == nil ? cleanLink : nil, file: file,
                                                       name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                                       password: password, onlyIfCached: onlyIfCached)
            dismiss()
            onDone(detail ?? L("Agregado a TorBox."))
        } catch {
            failure = error.localizedDescription
        }
    }
}
