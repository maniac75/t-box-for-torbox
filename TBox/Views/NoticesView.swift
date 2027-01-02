import SwiftUI

/// Los avisos de la cuenta en TorBox (los mismos que muestra su web), con opción de borrarlos.
struct NoticesView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.openURL) private var openURL
    @State private var notices: [TorBoxNotice] = []
    @State private var loading = true
    @State private var failure: String?
    @State private var confirmClear = false

    var body: some View {
        List {
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.footnote)
            }
            ForEach(notices) { notice in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: notice.title).font(.headline)
                    if !notice.message.isEmpty {
                        Text(verbatim: notice.message).font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack {
                        if let date = notice.createdAt.flatMap(TorBoxDate.parse) {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let url = notice.actionURL {
                            Button(notice.actionTitle ?? L("Abrir")) { openURL(url) }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.borderless)
                        }
                    }
                }
                .swipeActions {
                    // Sin role: .destructive (ver DownloadsView): la fila se quita del modelo en el mismo instante.
                    Button { remove(notice) } label: { Label("Borrar", systemImage: "trash") }
                        .tint(.red)
                }
            }
        }
        .overlay {
            if loading && notices.isEmpty {
                ProgressView()
            } else if notices.isEmpty && failure == nil {
                ContentUnavailableView(L("Sin avisos"),
                                       systemImage: "bell.slash",
                                       description: Text("Aquí aparecen los avisos que TorBox le manda a tu cuenta."))
            }
        }
        .navigationTitle("Avisos de TorBox")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Borrar todos") { confirmClear = true }
                    .disabled(notices.isEmpty)
            }
        }
        .confirmationDialog("¿Borrar todos los avisos?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Borrar todos", role: .destructive) { Task { await clearAll() } }
        } message: {
            Text("Se borran de tu cuenta de TorBox: tampoco se verán en su web.")
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        do {
            notices = try await state.api.notices()
            failure = nil
        } catch {
            if !TorBoxAPI.isCancellation(error) { failure = error.localizedDescription }
        }
        loading = false
    }

    private func remove(_ notice: TorBoxNotice) {
        withAnimation { notices.removeAll { $0.id == notice.id } }
        Task {
            do {
                try await state.api.clearNotices(id: notice.id)
            } catch {
                await load()
                // Después de recargar: una recarga buena limpia el aviso.
                failure = error.localizedDescription
            }
        }
    }

    private func clearAll() async {
        do {
            try await state.api.clearNotices()
            withAnimation { notices = [] }
        } catch {
            failure = error.localizedDescription
        }
    }
}
