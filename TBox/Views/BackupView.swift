import SwiftUI
import UniformTypeIdentifiers

/// Cuenta › Respaldo de ajustes: guarda los ajustes y favoritos en un archivo y los recupera desde uno.
struct BackupView: View {
    @EnvironmentObject private var state: AppState
    @State private var share: IdentifiedURL?
    @State private var incoming: Incoming?
    @State private var notice: String?
    @State private var errorText: String?

    /// Un respaldo elegido, a la espera de la confirmación.
    private struct Incoming: Identifiable {
        let id = UUID()
        let data: Data
        let summary: Backup.Summary
    }

    var body: some View {
        Form {
            Section {
                Button { create() } label: { Label("Crear respaldo", systemImage: "square.and.arrow.up") }
            } footer: {
                Text("Guarda un archivo con tus ajustes, tus favoritos y dónde quedaste en cada video. Elige dónde dejarlo: Archivos, iCloud Drive u otra app.")
            }

            Section {
                Button { pick() } label: { Label("Restaurar un respaldo", systemImage: "square.and.arrow.down") }
            } footer: {
                Text("Los ajustes del respaldo reemplazan a los de ahora. Los favoritos se suman a los que ya tienes.")
            }

            if let notice {
                Section { Label(notice, systemImage: "checkmark.circle").foregroundStyle(Brand.accent) }
            }
            if let errorText {
                Section { Label(errorText, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }

            Section {} footer: {
                Text("El respaldo no lleva tu API key de TorBox ni la de Pixeldrain, ni el bloqueo de la app, ni los avisos con ntfy, ni los archivos bajados al iPhone. Sirve para no configurar todo de nuevo cuando reinstalas T-Box.")
            }
        }
        .navigationTitle("Respaldo de ajustes")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $share) { item in ShareSheet(items: [item.url]) }
        .confirmationDialog("¿Restaurar este respaldo?",
                            isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }),
                            titleVisibility: .visible, presenting: incoming) { item in
            Button("Restaurar") { restore(item) }
        } message: { item in
            Text(Self.describe(item.summary))
        }
    }

    static func describe(_ s: Backup.Summary) -> String {
        let counts = String(format: L("Trae %d ajustes y %d favoritos."), s.settings, s.favorites)
        guard let created = s.created else { return counts }
        return String(format: L("Respaldo del %@."), created.formatted(date: .abbreviated, time: .shortened)) + " " + counts
    }

    private func create() {
        errorText = nil
        notice = nil
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let data = Backup.export(from: .standard, version: version)
        // Un archivo vacío no es un respaldo: no se comparte (el motivo queda en el diagnóstico).
        guard !data.isEmpty else {
            errorText = L("No se pudo crear el respaldo. Inténtalo de nuevo.")
            return
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Backup", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(Backup.fileName())
        do {
            try data.write(to: url, options: .atomic)
            share = IdentifiedURL(url: url)
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func pick() {
        errorText = nil
        notice = nil
        TorrentFilePicker.present(types: [.json], multiple: false) { urls in
            guard let url = urls.first else { return }
            do {
                let data = try Data(contentsOf: url)
                incoming = Incoming(data: data, summary: try Backup.summary(data))
            } catch Backup.Failure.newerFormat {
                errorText = L("Este respaldo es de una versión más nueva de T-Box. Actualiza la app y prueba de nuevo.")
            } catch Backup.Failure.notABackup {
                errorText = L("Ese archivo no es un respaldo de T-Box.")
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    private func restore(_ item: Incoming) {
        do {
            try Backup.restore(item.data, into: .standard)
            state.reloadLocalSettings()
            notice = L("Respaldo restaurado.")
            // El respaldo encendió la descarga automática o cambió su etiqueta (ver `Backup.restore`).
            if AppSettings.autoDownloadTagged, UserDefaults.standard.object(forKey: Backup.skipTaggedKey) != nil {
                notice = L("Respaldo restaurado.") + " " + String(format: L("La descarga automática quedó activada con la etiqueta «%@»: bajará solo lo que etiquetes desde ahora. Lo que ya la tenía, bájalo desde la biblioteca."), AppSettings.autoDownloadTag)
            }
            Diagnostics.log("BACKUP restored: \(item.summary.settings) settings, \(item.summary.favorites) favorites")
        } catch {
            errorText = L("Ese archivo no es un respaldo de T-Box.")
        }
    }
}
