import SwiftUI

/// Barra flotante sobre las pestañas: solo aparece cuando hay algo en curso.
struct ActivityBar: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var downloads: DownloadManager
    @State private var showSheet = false

    private var running: [DownloadManager.Item] { downloads.items.filter { $0.isActive } }
    private var allPaused: Bool { !running.isEmpty && running.allSatisfy { $0.status == .paused } }

    private var phoneProgress: Double? {
        let r = running.filter { $0.expected > 0 }
        guard !r.isEmpty else { return nil }
        let total = r.reduce(Int64(0)) { $0 + $1.expected }
        let got = r.reduce(Int64(0)) { $0 + $1.received }
        return total > 0 ? Double(got) / Double(total) : nil
    }

    var body: some View {
        let torbox = state.activeInTorBox.count
        if torbox > 0 || !running.isEmpty {
            Button { showSheet = true } label: {
                HStack(spacing: 10) {
                    if allPaused {
                        Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(summary(torbox: torbox)).font(.footnote.weight(.semibold)).lineLimit(1)
                        if let p = phoneProgress {
                            ProgressView(value: p).tint(Brand.accent)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.up").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
            .buttonStyle(.plain)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .sheet(isPresented: $showSheet) { ActivitySheet().presentationDetents([.medium, .large]) }
        }
    }

    private func summary(torbox: Int) -> String {
        var parts: [String] = []
        if torbox > 0 { parts.append(String(format: L("%d en TorBox"), torbox)) }
        if !running.isEmpty {
            var s = String(format: L("%d al iPhone"), running.count)
            if let p = phoneProgress { s += " \(Int(p * 100))%" }
            if allPaused { s += " · " + L("en pausa") }
            parts.append(s)
        }
        return parts.joined(separator: " · ")
    }
}

/// Panel con todo lo que está pasando: en TorBox, bajando al iPhone y terminado hace poco.
struct ActivitySheet: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.dismiss) private var dismiss
    @AppStorage("library.hideNames") private var hideNames = false
    @State private var toDelete: Torrent?
    @State private var confirmDeleteStalled = false
    @State private var confirmCancelAll = false
    @State private var failure: ActionFailure?

    private var stalled: [Torrent] {
        state.activeInTorBox.filter { $0.downloadState.lowercased().hasPrefix("stalled") || ($0.downloadSpeed == 0 && $0.progress == 0) }
    }

    var body: some View {
        NavigationStack {
            List {
                let torbox = state.activeInTorBox
                if !torbox.isEmpty {
                    Section {
                        ForEach(torbox) { t in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.name).font(.subheadline).lineLimit(2)
                                    .modifier(HiddenName(hidden: hideNames))
                                ProgressView(value: min(max(t.progress, 0), 1))
                                HStack {
                                    Text(t.stateText + " · \(Int(t.progress * 100))%")
                                    if t.shownSpeed > 0 { Text("↓ " + Fmt.speed(t.shownSpeed)) }
                                    if let eta = Fmt.eta(t.timeLeft) { Text("· " + eta) }
                                }
                                .font(.caption).foregroundStyle(.secondary)
                            }
                            .swipeActions {
                                Button { toDelete = t } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                                .tint(.red)
                            }
                        }
                    } header: {
                        HStack {
                            Text("En TorBox")
                            Spacer()
                            if !stalled.isEmpty {
                                Button(String(format: L("Eliminar detenidos (%d)"), stalled.count)) { confirmDeleteStalled = true }
                                    .font(.caption)
                            }
                        }
                    } footer: {
                        Text("Desliza a la izquierda para eliminar de TorBox lo que no avanza.")
                    }
                }
                let running = downloads.items.filter { $0.isActive }
                if !running.isEmpty {
                    Section {
                        ForEach(running) { item in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(.subheadline).lineLimit(2)
                                    if item.status != .queued {
                                        ProgressView(value: item.progress).tint(item.status == .paused ? .gray : Brand.accent)
                                    }
                                    Text(item.detailText)
                                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                                if item.canPause { PauseButton(item: item) }
                            }
                            .swipeActions {
                                Button { withAnimation { downloads.cancel(item) } } label: {
                                    Label("Cancelar", systemImage: "stop.circle")
                                }
                                .tint(.red)
                            }
                        }
                    } header: {
                        HStack {
                            Text("Bajando al iPhone")
                            Spacer()
                            if downloads.canPauseAll {
                                Button("Pausar todas") { downloads.pauseAll() }.font(.caption)
                            } else {
                                Button("Reanudar todas") { downloads.resumeAll() }.font(.caption)
                            }
                            Button("Cancelar todas") { confirmCancelAll = true }.font(.caption)
                        }
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if running.contains(where: { $0.status == .queued }) {
                                Text(String(format: L("Bajan %d a la vez; las demás parten solas cuando hay cupo."),
                                            DownloadManager.maxSimultaneous))
                            }
                            if AppSettings.wifiOnly {
                                Text("Solo con wifi: sin wifi, las descargas esperan hasta que vuelva.")
                            }
                        }
                    }
                }
                let done = downloads.items.filter { !$0.isActive }
                if !done.isEmpty {
                    Section {
                        ForEach(done) { item in
                            DownloadStatusRow(item: item)
                        }
                    } header: {
                        HStack {
                            Text("Terminado hace poco")
                            Spacer()
                            Button("Limpiar") { downloads.clearFinished() }.font(.caption)
                        }
                    }
                }
                if torbox.isEmpty && running.isEmpty && done.isEmpty {
                    Text("No hay nada en curso.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Actividad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { dismiss() } } }
            .refreshable { await state.refresh() }
            .confirmationDialog("¿Eliminar de TorBox?",
                                isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible, presenting: toDelete) { t in
                Button("Eliminar", role: .destructive) {
                    Task {
                        if let reason = await state.delete(t) {
                            failure = await .afterDialog(L("No se pudo eliminar"), reason)
                        }
                    }
                }
            } message: { t in if !hideNames { Text(t.name) } }
            .confirmationDialog(String(format: L("¿Eliminar de TorBox %d descargas detenidas?"), stalled.count),
                                isPresented: $confirmDeleteStalled, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) {
                    let list = stalled
                    Task {
                        var failed = 0
                        var last = ""
                        for t in list {
                            if let reason = await state.delete(t) { failed += 1; last = reason }
                        }
                        if failed > 0 {
                            failure = await .afterDialog(String(format: L("%d no se pudieron eliminar"), failed), last)
                        }
                    }
                }
            } message: {
                Text("Son las que no tienen seeds o no han avanzado nada. Se borran de tu cuenta de TorBox.")
            }
            .confirmationDialog("¿Cancelar todas las descargas al iPhone?", isPresented: $confirmCancelAll,
                                titleVisibility: .visible) {
                Button("Cancelar todas", role: .destructive) { downloads.cancelAll() }
            }
            .failureAlert($failure)
        }
    }
}

struct DownloadStatusRow: View {
    let item: DownloadManager.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.subheadline).lineLimit(2)
            switch item.status {
            case .queued:
                line(item.detailText, "hourglass", .secondary)
            case .running, .paused:
                ProgressView(value: item.progress).tint(item.status == .paused ? .gray : Brand.accent)
                Text(item.detailText)
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            case .done:
                line(L("Completada"), "checkmark.circle.fill", Brand.accent)
            case .savedToPhotos:
                line(L("Guardada en Fotos"), "photo.badge.checkmark", Brand.accent)
            case .failed(let msg):
                line(msg, "xmark.octagon.fill", .red)
            }
        }
    }

    /// Ícono y texto pegados. Con `Label`, dentro de una lista iOS separa el ícono y corre la línea divisoria.
    private func line(_ text: String, _ icon: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(color)
    }
}

/// Botón redondo de pausa / reanudar para una descarga al iPhone.
struct PauseButton: View {
    let item: DownloadManager.Item
    @EnvironmentObject private var downloads: DownloadManager

    var body: some View {
        let paused = item.status == .paused
        Button {
            if paused { downloads.resume(item) } else { downloads.pause(item) }
        } label: {
            Image(systemName: paused ? "play.circle.fill" : "pause.circle.fill")
                .font(.title2)
                .foregroundStyle(paused ? Brand.accent : Color.secondary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(paused ? L("Reanudar") : L("Pausar"))
    }
}

/// Aviso breve arriba de la pantalla ("Listo: …").
struct ToastView: View {
    @ObservedObject var toaster = Toaster.shared

    var body: some View {
        if let t = toaster.current {
            HStack(spacing: 10) {
                Image(systemName: t.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(t.isError ? Color.orange : Brand.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.footnote.weight(.semibold))
                    if let d = t.detail { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { withAnimation { toaster.current = nil } }
            .id(t.id)
        }
    }
}

/// Una acción que no resultó y por qué.
struct ActionFailure: Equatable {
    let title: String
    let reason: String

    /// Espera a que se cierre la pregunta que la originó: sin red el error llega al instante, y iOS puede no
    /// mostrar un aviso encima de otro que se está cerrando.
    static func afterDialog(_ title: String, _ reason: String) async -> ActionFailure {
        try? await Task.sleep(nanoseconds: 550_000_000)
        return ActionFailure(title: title, reason: reason)
    }
}

extension View {
    /// Dice qué no resultó y por qué. Se queda en pantalla hasta que la persona lo cierra.
    func failureAlert(_ failure: Binding<ActionFailure?>) -> some View {
        alert(failure.wrappedValue?.title ?? "",
              isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } }),
              presenting: failure.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { f in
            Text(f.reason)
        }
    }

    /// Agrega la barra de actividad sobre la barra de pestañas.
    func withActivityBar() -> some View {
        safeAreaInset(edge: .bottom) { ActivityBar() }
    }
}
