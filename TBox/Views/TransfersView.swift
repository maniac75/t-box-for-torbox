import SwiftUI

/// Envíos de TorBox a otros servicios (Gofile, 1fichier, Pixeldrain, Google Drive, OneDrive): avance y enlace final de cada uno.
struct TransfersView: View {
    @EnvironmentObject private var state: AppState
    @State private var jobs: [TransferJob] = []
    @State private var loaded = false
    /// Por qué no se pudo leer la lista.
    @State private var errorText: String?
    /// Por qué no se pudo cancelar o quitar. Aparte, para que la recarga siguiente no lo borre.
    @State private var actionError: String?
    /// Recargas seguidas que fallaron.
    @State private var misses = 0
    @State private var share: IdentifiedURL?
    @State private var notice: String?

    var body: some View {
        List {
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            if let actionError {
                Label(actionError, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            ForEach(jobs) { job in
                row(job)
                    .swipeActions {
                        // TorBox borra el envío de su lista, esté en curso, listo o fallido.
                        Button { Task { await cancel(job) } } label: {
                            if job.isActive { Label("Cancelar", systemImage: "xmark") }
                            else { Label("Quitar", systemImage: "trash") }
                        }
                        .tint(.red)
                    }
            }
            if loaded && jobs.isEmpty && errorText == nil {
                ContentUnavailableView("Sin envíos", systemImage: "paperplane",
                                       description: Text("Abre un archivo de tu biblioteca y elige a qué servicio enviarlo. TorBox lo sube por ti y aquí aparece el enlace."))
            }
            if !jobs.isEmpty {
                if jobs.contains(where: \.isFailed) {
                    Section {
                        Button(role: .destructive) { Task { await clearFailed() } } label: {
                            Label("Quitar los fallidos", systemImage: "trash")
                        }
                    }
                }
                Section {} footer: {
                    Text("Desliza un envío hacia la izquierda para cancelarlo o quitarlo de la lista. Si uno se queda en «Preparando» o en «Subiendo 0 %» varios minutos, quítalo y envíalo de nuevo.")
                }
                Section {} footer: {
                    Text("TorBox guarda los envíos terminados unos 7 días y los fallidos una hora. Los enlaces de Gofile, 1fichier y Pixeldrain los puede abrir cualquiera que los tenga.")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice).font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.bottom, 12)
            }
        }
        .navigationTitle("Envíos a otros servicios")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            actionError = nil
            await load(manual: true)
        }
        .task {
            await load()
            // Mientras haya algo subiendo se vuelve a preguntar cada 3 segundos (también si apareció al deslizar).
            while !Task.isCancelled {
                if jobs.contains(where: \.isActive) { await load() }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
        .sheet(item: $share) { item in ShareSheet(items: [item.url]) }
    }

    @ViewBuilder private func row(_ job: TransferJob) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name(job)).font(.subheadline.weight(.semibold)).lineLimit(2)
            HStack(spacing: 6) {
                Text(TransferService.named(job.integration))
                Text(verbatim: "·")
                Text(Self.statusText(job)).foregroundStyle(job.isFailed ? .red : job.isDone ? Brand.accent : .secondary)
            }
            .font(.caption).foregroundStyle(.secondary)
            if job.isActive {
                ProgressView(value: job.progress)
                    .accessibilityValue(Text(verbatim: "\(Int(job.progress * 100)) %"))
            } else if job.fileIsGone {
                Text("TorBox ya no tiene este archivo guardado. Agrega la descarga de nuevo y vuelve a enviarlo.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if job.isFailed, let detail = job.detail, !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            } else if let link = job.link {
                HStack {
                    Button {
                        UIPasteboard.general.string = link.absoluteString
                        flash(L("Enlace copiado"))
                    } label: { Label("Copiar enlace", systemImage: "link") }
                    Button { share = IdentifiedURL(url: link) } label: {
                        Label("Compartir", systemImage: "square.and.arrow.up")
                    }
                }
                .buttonStyle(.bordered)
                .font(.footnote)
            }
        }
        .padding(.vertical, 2)
    }

    /// El nombre del archivo; si TorBox no lo manda (pasa cuando falla), el de la descarga de la biblioteca.
    private func name(_ job: TransferJob) -> String {
        if let short = job.shortName { return short }
        if let hash = job.hash,
           let item = (state.torrents + state.webDownloads).first(where: { $0.hash?.lowercased() == hash }) {
            return item.name
        }
        return L("Archivo")
    }

    static func statusText(_ job: TransferJob) -> String {
        switch job.status {
        case "pending": return L("En espera")
        case "preparing": return L("Preparando")
        case "uploading": return String(format: L("Subiendo %d %%"), Int(job.progress * 100))
        case "completed": return L("Listo")
        case "failed": return L("Falló")
        default: return job.status
        }
    }

    private func load(manual: Bool = false) async {
        #if DEBUG
        if Demo.isOn { jobs = Demo.transfers; loaded = true; return }
        #endif
        do {
            jobs = try await state.api.transferJobs()
            errorText = nil
            misses = 0
        } catch {
            guard !TorBoxAPI.isCancellation(error) else { return }
            misses += 1
            // Un corte suelto no se avisa; varios seguidos sí, porque el avance que se ve ya es antiguo.
            if jobs.isEmpty {
                errorText = error.localizedDescription
            } else if manual || misses >= 3 {
                errorText = String(format: L("No se pudo actualizar, así que el avance puede ser antiguo: %@"), error.localizedDescription)
            }
        }
        loaded = true
    }

    private func cancel(_ job: TransferJob) async {
        actionError = nil
        do { try await state.api.cancelTransfer(id: job.id) }
        catch { actionError = error.localizedDescription }
        await load()
    }

    private func clearFailed() async {
        actionError = nil
        for job in jobs where job.isFailed {
            do { try await state.api.cancelTransfer(id: job.id) }
            catch { actionError = String(format: L("No se pudieron quitar todos: %@"), error.localizedDescription) }
        }
        await load()
    }

    private func flash(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation { if notice == text { notice = nil } }
        }
    }
}
