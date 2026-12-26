import SwiftUI

/// Ajustes de la cuenta de TorBox que se pueden cambiar sin entrar a la web. Cada cambio se guarda al tiro en TorBox.
struct TorBoxSettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var settings = TorBoxSettings()
    @State private var loaded = false
    @State private var failure: String?
    @State private var saving = false
    @State private var editingGoogle = false
    @State private var editingOneDrive = false
    @State private var folderText = ""

    var body: some View {
        Form {
            if !loaded {
                Section {
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                        Button("Reintentar") { Task { await load() } }
                    } else {
                        HStack { ProgressView(); Text("Cargando…").foregroundStyle(.secondary) }
                    }
                }
            } else {
                Section {
                    Picker("Sembrar torrents", selection: bind(\.seedTorrents, "seed_torrents")) {
                        Text("Automático").tag(1)
                        Text("Siempre").tag(2)
                        Text("Nunca").tag(3)
                    }
                } header: {
                    Text("Torrents")
                } footer: {
                    Text("Si TorBox sigue compartiendo un torrent después de bajarlo. «Automático» deja que TorBox decida. Vale para los torrents que agregues desde ahora.")
                }

                Section {
                    Toggle("Permitir descargas en .zip", isOn: bind(\.allowZipped, "allow_zipped"))
                    Toggle("Agregar el nombre del archivo a los enlaces", isOn: bind(\.appendFilename, "append_filename_to_links"))
                } header: {
                    Text("Enlaces de descarga")
                } footer: {
                    Text("Con el .zip permitido, TorBox puede guardar como un solo archivo las descargas con muchos archivos. El nombre en el enlace ayuda a los reproductores que no lo reconocen de otra forma.")
                }

                Section {
                    Toggle("Correo", isOn: bind(\.emailNotifications, "email_notifications"))
                    Toggle("Discord", isOn: bind(\.discordNotifications, "discord_notifications"))
                    Toggle("Telegram", isOn: bind(\.telegramNotifications, "telegram_notifications"))
                } header: {
                    Text("Avisos que manda TorBox")
                } footer: {
                    Text("Son los avisos del propio TorBox, aparte de las notificaciones de T-Box. Discord y Telegram necesitan estar conectados en torbox.app.")
                }

                Section {
                    folderRow("Google Drive", settings.googleDriveFolder) { editingGoogle = true }
                    folderRow("OneDrive", settings.oneDrivePath) { editingOneDrive = true }
                } header: {
                    Text("Carpetas de tu nube")
                } footer: {
                    Text("Dónde deja TorBox los archivos que envías a Google Drive y OneDrive.")
                }

                if let failure {
                    Section { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }

                Section {
                    Link(destination: URL(string: "https://torbox.app/settings")!) {
                        Label("Todos los ajustes en torbox.app", systemImage: "safari")
                    }
                } footer: {
                    Text("Estos ajustes son de tu cuenta: rigen también en la web, en Stremio y en cualquier otra app.")
                }
            }
        }
        .disabled(saving)
        .alert(Text(verbatim: "Google Drive"), isPresented: $editingGoogle) {
            TextField("Enlace de la carpeta", text: $folderText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Guardar") { setFolder(CloudFolder.googleID(from: folderText), \.googleDriveFolder, "google_drive_folder_id") }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Abre la carpeta en Google Drive, copia su enlace y pégalo aquí. Déjalo vacío para usar la carpeta principal.")
        }
        .alert(Text(verbatim: "OneDrive"), isPresented: $editingOneDrive) {
            TextField(text: $folderText) { Text(verbatim: "/Movies") }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Guardar") { setFolder(CloudFolder.oneDrivePath(from: folderText), \.oneDrivePath, "onedrive_save_path") }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Escribe el nombre de la carpeta igual que en OneDrive. Si está dentro de otra, sepáralas con una barra. Déjalo vacío para usar la carpeta principal.")
        }
        .navigationTitle("Ajustes de TorBox")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func folderRow(_ title: String, _ folder: String, edit: @escaping () -> Void) -> some View {
        Button {
            folderText = folder
            edit()
        } label: {
            LabeledContent {
                Text(folder.isEmpty ? L("Carpeta principal") : folder).lineLimit(1).truncationMode(.middle)
            } label: {
                Text(verbatim: title).foregroundStyle(Color.primary)
            }
        }
    }

    private func setFolder(_ folder: String?, _ path: WritableKeyPath<TorBoxSettings, String>, _ key: String) {
        guard let folder else {
            failure = L("Eso no parece una carpeta. No se cambió nada.")
            return
        }
        failure = nil
        bind(path, key).wrappedValue = folder
    }

    private func load() async {
        #if DEBUG
        if Demo.isOn { loaded = true; return }
        #endif
        do {
            settings = try await state.api.torBoxSettings()
            failure = nil
            loaded = true
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Enlaza un control con un ajuste: al cambiarlo se manda solo ese valor a TorBox y, si falla, vuelve atrás.
    private func bind<V: Equatable>(_ path: WritableKeyPath<TorBoxSettings, V>, _ key: String) -> Binding<V> {
        Binding(get: { settings[keyPath: path] }, set: { value in
            let previous = settings[keyPath: path]
            guard value != previous else { return }
            settings[keyPath: path] = value
            Task { await save(key, value: value) { settings[keyPath: path] = previous } }
        })
    }

    private func save(_ key: String, value: Any, undo: () -> Void) async {
        #if DEBUG
        if Demo.isOn { return }
        #endif
        saving = true
        defer { saving = false }
        do {
            try await state.api.editSettings([key: value])
            failure = nil
        } catch {
            undo()
            failure = String(format: L("TorBox no guardó el cambio: %@"), error.localizedDescription)
        }
    }
}
