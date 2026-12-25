import SwiftUI

/// Qué video se quiere ver convertido por TorBox.
struct StreamRequest: Identifiable {
    let kind: ItemKind
    let itemID: Int
    let file: TorrentFile
    var id: String { "\(kind.rawValue)-\(itemID)-\(file.id)" }
}

/// Streaming de TorBox (plan Pro): TorBox convierte el video y deja elegir audio, subtítulos y calidad.
/// Sirve para ver en el iPhone formatos que el reproductor no abre (MKV) y para que suene en un Chromecast.
struct StreamView: View {
    let request: StreamRequest
    let onPlay: (URL) -> Void
    let onCast: (URL) -> Void

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var info: StreamInfo?
    @State private var failure: String?
    @State private var audio = 0
    @State private var subtitle = -1
    @State private var quality = -1
    @State private var preparing = false

    var body: some View {
        NavigationStack {
            Form {
                Section { FileRow(file: request.file) }
                if let info {
                    Section {
                        if info.audios.count > 1 {
                            Picker("Audio", selection: $audio) {
                                ForEach(info.audios) { Text(verbatim: $0.label).tag($0.id) }
                            }
                        } else if let only = info.audios.first {
                            LabeledContent("Audio", value: only.label)
                        }
                        Picker("Subtítulos", selection: $subtitle) {
                            Text("Ninguno").tag(-1)
                            ForEach(info.subtitles) { Text(verbatim: $0.label).tag($0.id) }
                        }
                        Picker("Calidad", selection: $quality) {
                            Text("Original").tag(-1)
                            ForEach(info.lowerQualities, id: \.index) { Text(verbatim: "\($0.height)p").tag($0.index) }
                        }
                    } footer: {
                        if let codec = info.audios.first(where: { $0.id == audio })?.codec, !StreamInfo.castPlaysAudio(codec) {
                            Text(String(format: L("El audio original (%@) no suena en la mayoría de los Chromecast. La versión convertida de TorBox sí."), codec.uppercased()))
                        } else {
                            Text("Una calidad más baja gasta menos datos. TorBox solo incluye subtítulos de texto.")
                        }
                    }

                    Section {
                        Button { Task { await start(onPlay) } } label: {
                            Label("Reproducir aquí", systemImage: "play.fill")
                        }
                        Button { Task { await start(onCast) } } label: {
                            Label("Enviar a Chromecast", systemImage: "tv")
                        }
                    }
                    .disabled(preparing)

                    if preparing {
                        Section { HStack { ProgressView(); Text("TorBox está preparando el video…").foregroundStyle(.secondary) } }
                    }
                } else if failure == nil {
                    Section { HStack { ProgressView(); Text("Leyendo el video…").foregroundStyle(.secondary) } }
                }
                if let failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    } footer: {
                        Text("El streaming de TorBox es del plan Pro. Si tienes Pro y falla, cuéntalo en el Discord de T-Box con este mensaje.")
                    }
                }
            }
            .navigationTitle("Streaming de TorBox")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        do {
            let first = try await state.api.createStream(kind: request.kind, id: request.itemID, fileID: request.file.id)
            audio = first.defaultAudio
            info = first
        } catch {
            failure = error.localizedDescription
        }
    }

    private func start(_ then: (URL) -> Void) async {
        preparing = true
        defer { preparing = false }
        do {
            let chosen = try await state.api.createStream(kind: request.kind, id: request.itemID, fileID: request.file.id,
                                                          audio: audio, subtitle: subtitle >= 0 ? subtitle : nil,
                                                          resolution: quality >= 0 ? quality : nil)
            guard let url = chosen.hlsURL else { throw APIError.invalidLink }
            failure = nil
            dismiss()
            then(url)
        } catch {
            failure = error.localizedDescription
        }
    }
}
