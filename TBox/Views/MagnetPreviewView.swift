import SwiftUI

/// Lo que trae un magnet antes de agregarlo: nombre, tamaño y la lista de archivos.
struct MagnetPreviewView: View {
    let hash: String
    let title: String

    @EnvironmentObject private var state: AppState
    @State private var info: MagnetInfo?
    /// Qué decir si no se pudo leer.
    @State private var failure: String?

    var body: some View {
        List {
            if let info {
                Section {
                    Text(info.name ?? title).font(.subheadline.weight(.semibold))
                    LabeledContent("Tamaño", value: Fmt.bytes(info.size))
                    LabeledContent("Archivos", value: "\(info.files.count)")
                    if let seeds = info.seeds, let peers = info.peers, seeds + peers > 0 {
                        LabeledContent("Fuentes", value: String(format: L("%d con el archivo completo · %d bajando"), seeds, peers))
                    }
                }
                if !info.files.isEmpty {
                    Section("Archivos") {
                        ForEach(info.files.prefix(500)) { file in
                            HStack(spacing: 12) {
                                Image(systemName: MediaKind.symbol(forExtension: file.ext))
                                    .foregroundStyle(Brand.accent)
                                    .frame(width: 24)
                                    .accessibilityHidden(true)
                                Text(file.shortName).font(.footnote).lineLimit(3)
                                Spacer()
                                Text(Fmt.bytes(file.size)).font(.caption).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if info.files.count > 500 {
                            Text(String(format: L("Y %d archivos más."), info.files.count - 500))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if let failure {
                ContentUnavailableView {
                    Label("No se pudo leer este torrent", systemImage: "questionmark.folder")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Reintentar") { Task { await load() } }
                }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Buscando los archivos… Puede tardar hasta medio minuto.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Qué trae")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        failure = nil
        do { info = try await state.api.magnetInfo(hash: hash) }
        catch {
            guard !TorBoxAPI.isCancellation(error) else { return }
            failure = MagnetInfo.wasNotFound(error)
                ? L("TorBox no encontró sus datos en la red ahora. Puedes agregarlo igual.")
                : error.localizedDescription
        }
    }
}
