import SwiftUI

/// Etiquetas de la cuenta de TorBox (rutas tags/, TorBox v9.4): cuántos elementos tiene cada una y cuánto pesan,
/// y renombrar o borrar una etiqueta en todos sus elementos de una vez.
struct TagsView: View {
    @EnvironmentObject private var state: AppState
    @State private var tags: [TagInfo] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var renaming: TagInfo?
    @State private var newName = ""
    @State private var deleting: TagInfo?
    @State private var working = false

    var body: some View {
        List {
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.footnote)
            }
            if !tags.isEmpty {
                Section {
                    ForEach(tags) { tag in
                        row(tag)
                            .swipeActions {
                                // Sin role: .destructive (ver DownloadsView): la fila se quitaría del modelo al instante.
                                Button { deleting = tag } label: { Label("Borrar", systemImage: "trash") }
                                    .tint(.red)
                                Button { startRename(tag) } label: { Label("Renombrar", systemImage: "pencil") }
                                    .tint(.blue)
                            }
                            .contextMenu {
                                Button { startRename(tag) } label: { Label("Renombrar", systemImage: "pencil") }
                                Button(role: .destructive) { deleting = tag } label: { Label("Borrar", systemImage: "trash") }
                            }
                    }
                } footer: {
                    Text("Desliza una etiqueta para renombrarla o borrarla en todos sus elementos. Los elementos no se borran.")
                }
            }
        }
        .disabled(working)
        .overlay {
            if loading && tags.isEmpty {
                ProgressView()
            } else if tags.isEmpty && failure == nil {
                ContentUnavailableView(L("Sin etiquetas"),
                                       systemImage: "tag",
                                       description: Text("Ponle etiquetas a tus descargas desde su detalle. Aquí ves cuántos elementos tiene cada una y cuánto pesan."))
            }
        }
        .navigationTitle("Etiquetas")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Renombrar etiqueta", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Nombre", text: $newName)
                .textInputAutocapitalization(.never)
            Button("Cancelar", role: .cancel) { renaming = nil }
            Button("Guardar") {
                if let tag = renaming { Task { await rename(tag, to: newName) } }
                renaming = nil
            }
        } message: {
            if renaming?.isPhoneTag == true {
                Text("Cambia en todos sus elementos. Con otro nombre, la descarga automática al iPhone deja de usarla.")
            } else {
                Text("Cambia en todos sus elementos.")
            }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { tag in
            Button("Borrar etiqueta", role: .destructive) { Task { await delete(tag) } }
        } message: { tag in
            Text(String(format: L("Se quita de %d elementos en TorBox. Los elementos no se borran."), tag.count))
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func row(_ tag: TagInfo) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label { Text(verbatim: tag.name) } icon: { Image(systemName: tag.isPhoneTag ? "iphone" : "tag") }
            Text(summary(tag))
                .font(.caption).foregroundStyle(.secondary)
            if tag.isPhoneTag {
                Text("La usa la descarga automática al iPhone.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func summary(_ tag: TagInfo) -> String {
        if tag.count == 1 { return String(format: L("1 elemento · %@"), Fmt.bytes(tag.totalSize)) }
        return String(format: L("%d elementos · %@"), tag.count, Fmt.bytes(tag.totalSize))
    }

    private var deleteTitle: String {
        guard let deleting else { return "" }
        return String(format: L("¿Borrar la etiqueta «%@»?"), deleting.name)
    }

    private func startRename(_ tag: TagInfo) {
        newName = tag.name
        renaming = tag
    }

    private func load() async {
        #if DEBUG
        if Demo.isOn { tags = Demo.tags; loading = false; return }
        #endif
        do {
            tags = try await state.api.myTags()
            failure = nil
        } catch {
            if !TorBoxAPI.isCancellation(error) { failure = error.localizedDescription }
        }
        loading = false
    }

    private func rename(_ tag: TagInfo, to name: String) async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean != tag.name else { return }
        working = true
        defer { working = false }
        var problem: String?
        do {
            try await state.api.renameTag(id: tag.id, to: clean)
            // Si era la etiqueta de la descarga automática, el ajuste la sigue con su nombre nuevo.
            if tag.isPhoneTag { AppSettings.autoDownloadTag = clean }
        } catch APIError.http(let code, _) where code == 409 {
            problem = String(format: L("Ya tienes una etiqueta llamada «%@»."), clean)
        } catch {
            problem = error.localizedDescription
        }
        await load()
        // Después de recargar: una recarga buena limpia el aviso.
        if let problem { failure = problem }
        await state.refresh()
    }

    private func delete(_ tag: TagInfo) async {
        working = true
        defer { working = false }
        var problem: String?
        do {
            try await state.api.deleteTag(id: tag.id)
            withAnimation { tags.removeAll { $0.id == tag.id } }
        } catch {
            problem = error.localizedDescription
        }
        await load()
        if let problem { failure = problem }
        await state.refresh()
    }
}
