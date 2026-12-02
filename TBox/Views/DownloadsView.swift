import SwiftUI
import QuickLook

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @StateObject private var ui = LocalFileUI()

    var body: some View {
        NavigationStack {
            List {
                if !downloads.items.isEmpty {
                    Section {
                        ForEach(downloads.items) { item in
                            HStack(spacing: 12) {
                                DownloadStatusRow(item: item)
                                if item.canPause { PauseButton(item: item) }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { if downloads.canRetry(item) { downloads.retry(item) } }
                            .swipeActions(edge: .leading) {
                                if downloads.canRetry(item) {
                                    Button { downloads.retry(item) } label: {
                                        Label("Reintentar", systemImage: "arrow.clockwise")
                                    }
                                    .tint(.blue)
                                }
                            }
                            .swipeActions {
                                if item.isActive {
                                    Button { withAnimation { downloads.cancel(item) } } label: {
                                        Label("Cancelar", systemImage: "stop.circle")
                                    }
                                    .tint(.red)
                                }
                            }
                            .contextMenu {
                                if downloads.canRetry(item) {
                                    Button { downloads.retry(item) } label: {
                                        Label("Reintentar", systemImage: "arrow.clockwise")
                                    }
                                }
                                if item.status == .running {
                                    Button { downloads.pause(item) } label: { Label("Pausar", systemImage: "pause") }
                                }
                                if item.status == .paused {
                                    Button { downloads.resume(item) } label: { Label("Reanudar", systemImage: "play") }
                                }
                                if item.isActive {
                                    Button(role: .destructive) { downloads.cancel(item) } label: {
                                        Label("Cancelar", systemImage: "stop.circle")
                                    }
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text("Descargas")
                            Spacer()
                            Button("Limpiar") { downloads.clearFinished() }.font(.caption)
                        }
                    } footer: {
                        VStack(alignment: .leading, spacing: 6) {
                            if downloads.items.contains(where: { downloads.canRetry($0) }) {
                                Text("Toca una descarga fallida para reintentarla: sigue desde donde quedó o pide un enlace nuevo a TorBox.")
                            }
                            if downloads.usesForegroundDownloads {
                                Label("En tu instalación, iOS no permite descargas en segundo plano. Mantén T-Box abierta mientras descarga y no la cierres desde el selector de apps.",
                                      systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }

                Section {
                    if downloads.localFiles.isEmpty {
                        Text("Nada todavía. Lo que descargues queda también en la app Archivos › En mi iPhone › T-Box.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(downloads.localFiles, id: \.self) { url in
                        LocalFileCell(url: url, ui: ui, delete: { downloads.deleteLocal(url) }) {
                            downloads.reloadLocalFiles()
                        }
                    }
                } header: {
                    Text("Guardado en T-Box")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(storageText)
                        if !downloads.localFiles.isEmpty {
                            Text("Mantén presionado un archivo para ver todo lo que puedes hacer con él, o deslízalo.")
                        }
                    }
                }
            }
            .navigationTitle("En el iPhone")
            .navigationDestination(for: URL.self) { LocalFolderView(folder: $0) }
            .refreshable { downloads.reloadLocalFiles() }
            .onAppear { downloads.reloadLocalFiles() }
            .modifier(LocalFilePresentation(ui: ui))
        }
    }

    /// "T-Box ocupa 3,2 GB · quedan 41 GB libres en el iPhone"
    private var storageText: String {
        let used = String(format: L("T-Box ocupa %@"), Fmt.bytes(downloads.localBytes))
        guard let free = downloads.freeBytes else { return used }
        return used + " · " + String(format: L("quedan %@ libres en el iPhone"), Fmt.bytes(free))
    }
}

// MARK: - Archivos locales

/// Lo que se abre desde una lista de archivos locales: reproductor, vista previa, compartir y avisos.
final class LocalFileUI: ObservableObject {
    @Published var playing: IdentifiedURL?
    @Published var previewURL: URL?
    @Published var shareURL: IdentifiedURL?
    @Published var notice: String?

    static let playable: Set<String> = ["mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav"]

    func open(_ url: URL) {
        if Self.playable.contains(url.pathExtension.lowercased()) {
            playing = IdentifiedURL(url: url, key: "local-" + url.lastPathComponent)
        } else {
            previewURL = url
        }
    }

    func share(_ url: URL) {
        shareURL = IdentifiedURL(url: url)
    }

    func saveToPhotos(_ url: URL) {
        DownloadManager.saveToPhotos(url) { result in
            DispatchQueue.main.async {
                switch result {
                case .success: self.notice = L("Guardado en Fotos")
                case .failure(let err): self.notice = err.localizedDescription
                }
            }
        }
    }

    func unzip(_ url: URL, then reload: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                _ = try DownloadManager.unzip(url)
                try? FileManager.default.removeItem(at: url)
                DispatchQueue.main.async {
                    Toaster.shared.show(L("Descomprimido"), detail: url.lastPathComponent)
                    reload()
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async { self.notice = message }
            }
        }
    }

}

/// Reproductor, vista previa, hoja de compartir y avisos de una lista de archivos locales.
struct LocalFilePresentation: ViewModifier {
    @ObservedObject var ui: LocalFileUI

    func body(content: Content) -> some View {
        content
            .quickLookPreview($ui.previewURL)
            .alert(ui.notice ?? "", isPresented: Binding(get: { ui.notice != nil }, set: { if !$0 { ui.notice = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .fullScreenCover(item: $ui.playing) { item in
                PlayerView(url: item.url, resumeKey: item.key)
            }
            .sheet(item: $ui.shareURL) { item in
                ShareSheet(items: [item.url])
            }
    }
}

/// Una fila de archivo o carpeta, con sus acciones al tocar, deslizar o mantener presionado.
struct LocalFileCell: View {
    let url: URL
    @ObservedObject var ui: LocalFileUI
    /// Borra el archivo y lo saca de la lista en el mismo instante.
    let delete: () -> Void
    let reload: () -> Void
    @Environment(\.openURL) private var openURL

    private var ext: String { url.pathExtension.lowercased() }
    private var isFolder: Bool { url.hasDirectoryPath }

    var body: some View {
        Group {
            if isFolder {
                NavigationLink(value: url) { LocalFileRow(url: url) }
            } else {
                Button { ui.open(url) } label: { LocalFileRow(url: url) }
                    .tint(.primary)
            }
        }
        .swipeActions {
            // Sin role: .destructive: con ese rol iOS da la fila por eliminada en el acto y, si la lista
            // se entera un instante después, queda descuadrada y la app se cierra.
            Button { withAnimation { delete() } } label: {
                Label("Borrar", systemImage: "trash")
            }
            .tint(.red)
            Button { ui.share(url) } label: { Label("Guardar en…", systemImage: "folder") }
                .tint(.blue)
        }
        .swipeActions(edge: .leading) {
            if MediaKind.canSaveToPhotos(ext) {
                Button { ui.saveToPhotos(url) } label: { Label("A Fotos", systemImage: "photo.on.rectangle") }
                    .tint(Brand.accent)
            }
            if ext == "zip" {
                Button { ui.unzip(url, then: reload) } label: { Label("Descomprimir", systemImage: "doc.zipper") }
                    .tint(.orange)
            }
            Button { ui.share(url) } label: { Label("Compartir", systemImage: "square.and.arrow.up") }
                .tint(.gray)
        }
        .contextMenu {
            if !isFolder {
                Button { ui.open(url) } label: { Label("Abrir", systemImage: "arrow.up.forward.app") }
            }
            if MediaKind.canSaveToPhotos(ext) {
                Button { ui.saveToPhotos(url) } label: { Label("Guardar en Fotos", systemImage: "photo.on.rectangle") }
            }
            if ext == "zip" {
                Button { ui.unzip(url, then: reload) } label: { Label("Descomprimir", systemImage: "doc.zipper") }
            }
            Button { ui.share(url) } label: { Label("Compartir o guardar en otra carpeta…", systemImage: "square.and.arrow.up") }
            if isFolder {
                Button {
                    if let files = URL(string: "shareddocuments://" + url.path) { openURL(files) }
                } label: { Label("Abrir en la app Archivos", systemImage: "folder") }
            }
            Divider()
            Button(role: .destructive) { withAnimation { delete() } } label: {
                Label("Borrar", systemImage: "trash")
            }
        }
    }
}

/// Lo que hay dentro de una carpeta descargada (por ejemplo, un .zip descomprimido).
struct LocalFolderView: View {
    let folder: URL
    @EnvironmentObject private var downloads: DownloadManager
    @StateObject private var ui = LocalFileUI()
    @State private var files: [URL] = []

    var body: some View {
        List {
            if files.isEmpty {
                Text("Esta carpeta está vacía.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(files, id: \.self) { url in
                LocalFileCell(url: url, ui: ui, delete: {
                    files.removeAll { $0 == url }
                    try? FileManager.default.removeItem(at: url)
                    downloads.refreshStorage()
                }) {
                    load()
                    downloads.reloadLocalFiles()
                }
            }
        }
        .navigationTitle(folder.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { load() }
        .refreshable { load() }
        .modifier(LocalFilePresentation(ui: ui))
    }

    /// Carpetas primero; después archivos por nombre.
    private func load() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder,
                                                                 includingPropertiesForKeys: [.isDirectoryKey],
                                                                 options: [.skipsHiddenFiles])) ?? []
        files = urls.sorted { a, b in
            if a.hasDirectoryPath != b.hasDirectoryPath { return a.hasDirectoryPath }
            return a.lastPathComponent.localizedStandardCompare(b.lastPathComponent) == .orderedAscending
        }
    }
}

struct LocalFileRow: View {
    let url: URL

    private var icon: String {
        if url.hasDirectoryPath { return "folder.fill" }
        let ext = url.pathExtension.lowercased()
        if LocalFileUI.playable.contains(ext) { return "play.rectangle" }
        if MediaKind.isPhoto(ext) { return "photo" }
        if ext == "zip" { return "doc.zipper" }
        if ext == "pdf" { return "doc.richtext" }
        return "doc"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Brand.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent).lineLimit(2)
                if url.hasDirectoryPath {
                    Text("Carpeta").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(Fmt.bytes(Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
