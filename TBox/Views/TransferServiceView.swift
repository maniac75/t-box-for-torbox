import SwiftUI

/// Las API key de Gofile, 1fichier y Pixeldrain, para que TorBox suba a la cuenta de la persona. Viven solo en el llavero.
enum ServiceKey {
    static func value(for service: TransferService) -> String? {
        guard let account = service.keyAccount else { return nil }
        let key = Keychain.load(account: account)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    static func save(_ key: String?, for service: TransferService) {
        guard let account = service.keyAccount else { return }
        let clean = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if clean.isEmpty { Keychain.delete(account: account) } else { Keychain.save(clean, account: account) }
    }

    static func removeAll() {
        for service in TransferService.allCases { save(nil, for: service) }
    }
}

/// Todo lo que se configura de un servicio al que TorBox sube archivos: la API key, o la conexión y la carpeta.
struct TransferServiceView: View {
    let service: TransferService
    @State private var hasKey = false
    @State private var askKey = false
    @State private var keyText = ""
    @State private var pass: CloudPass?
    @State private var connecting = false

    var body: some View {
        Form {
            if service.signInProvider == nil {
                keySection
            } else {
                connectionSection
                CloudFolderSection(service: service)
            }
        }
        .navigationTitle(Text(verbatim: service.title))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .alert("API key", isPresented: $askKey) {
            SecureField("API key", text: $keyText)
            Button("Guardar") {
                ServiceKey.save(keyText, for: service)
                keyText = ""
                reload()
            }
            Button("Cancelar", role: .cancel) { keyText = "" }
        }
        .fullScreenCover(isPresented: $connecting, onDismiss: { reload() }) {
            CloudSignInView(service: service) {}
        }
    }

    private func reload() {
        hasKey = ServiceKey.value(for: service) != nil
        pass = CloudAccess.pass(for: service)
    }

    private var keySection: some View {
        Section {
            if hasKey {
                LabeledContent("API key", value: L("Guardada"))
                Button("Quitar la API key", role: .destructive) {
                    ServiceKey.save(nil, for: service)
                    reload()
                }
            } else {
                Button("Agregar API key") { askKey = true }
                if let page = service.keyPage {
                    Link(destination: page) { Label(String(format: L("Buscar mi API key en %@"), service.title), systemImage: "safari") }
                }
            }
        } header: {
            Text("Tu cuenta")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                switch service {
                case .gofile: Text("Es opcional: sin ella, Gofile recibe los archivos igual, pero no quedan en tu cuenta. En la página de tu perfil aparece como «Account Token».")
                case .onefichier: Text("Es opcional: sin ella, 1fichier recibe los archivos igual, pero no quedan en tu cuenta. En la página de tu cuenta está en «API Key - Associated Devices».")
                default: Text("Pixeldrain solo recibe archivos en una cuenta, así que sin la API key no se puede enviar.")
                }
                Text("Se guarda en el llavero del iPhone y se manda a TorBox solo al enviar un archivo.")
            }
        }
    }

    private var connectionSection: some View {
        Section {
            if let pass {
                LabeledContent("Conexión", value: String(format: L("Hasta las %@"), pass.expires.formatted(date: .omitted, time: .shortened)))
                Button("Desconectar", role: .destructive) {
                    CloudAccess.disconnect([service])
                    reload()
                }
            } else {
                Button("Conectar") { connecting = true }
            }
        } header: {
            Text("Tu cuenta")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("El permiso dura cerca de una hora y queda solo en el llavero del iPhone. Si no estás conectado, T-Box te lo pide al enviar.")
                if service == .googledrive {
                    Text("Google deja a TorBox ver solo los archivos que sube.")
                } else {
                    Text("Microsoft le da a TorBox acceso a todo tu OneDrive.")
                }
            }
        }
    }
}

/// La carpeta de Google Drive u OneDrive donde TorBox deja lo que sube. Es un ajuste de la cuenta de TorBox.
private struct CloudFolderSection: View {
    let service: TransferService
    @EnvironmentObject private var state: AppState
    @State private var folder: String?
    @State private var failure: String?
    @State private var editing = false
    @State private var saving = false
    @State private var text = ""

    private var isGoogle: Bool { service == .googledrive }

    var body: some View {
        Section {
            if let folder {
                Button {
                    text = folder
                    editing = true
                } label: {
                    LabeledContent {
                        Text(folder.isEmpty ? L("Carpeta principal") : folder).lineLimit(1).truncationMode(.middle)
                    } label: {
                        Text("Carpeta").foregroundStyle(Color.primary)
                    }
                }
                .disabled(saving)
            } else if failure != nil {
                Button("Reintentar") { Task { await load() } }
            } else {
                HStack { ProgressView(); Text("Cargando…").foregroundStyle(.secondary) }
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("Dónde quedan los archivos")
        } footer: {
            Text("Es el mismo ajuste de torbox.app: vale también para lo que envíes desde la web.")
        }
        .task { if folder == nil { await load() } }
        .alert("Carpeta", isPresented: $editing) {
            TextField(text: $text) { isGoogle ? Text("Enlace de la carpeta") : Text(verbatim: "/Movies") }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Guardar") { Task { await save() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            if isGoogle {
                Text("Abre la carpeta en Google Drive, copia su enlace y pégalo aquí. Déjalo vacío para usar la carpeta principal.")
            } else {
                Text("Escribe el nombre de la carpeta igual que en OneDrive. Si está dentro de otra, sepáralas con una barra. Déjalo vacío para usar la carpeta principal.")
            }
        }
    }

    private func load() async {
        failure = nil
        #if DEBUG
        if Demo.isOn { folder = ""; return }
        #endif
        do {
            let settings = try await state.api.torBoxSettings()
            folder = isGoogle ? settings.googleDriveFolder : settings.oneDrivePath
        } catch {
            if !TorBoxAPI.isCancellation(error) { failure = error.localizedDescription }
        }
    }

    private func save() async {
        guard let wanted = isGoogle ? CloudFolder.googleID(from: text) : CloudFolder.oneDrivePath(from: text) else {
            failure = L("Eso no parece una carpeta. No se cambió nada.")
            return
        }
        failure = nil
        guard wanted != folder else { return }
        #if DEBUG
        if Demo.isOn { folder = wanted; return }
        #endif
        saving = true
        defer { saving = false }
        do {
            try await state.api.editSettings([isGoogle ? "google_drive_folder_id" : "onedrive_save_path": wanted])
            folder = wanted
        } catch {
            failure = String(format: L("TorBox no guardó el cambio: %@"), error.localizedDescription)
        }
    }
}
