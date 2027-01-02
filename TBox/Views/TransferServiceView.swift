import SwiftUI

/// Las API key de Gofile, 1fichier y Pixeldrain, para que TorBox suba a la cuenta de la persona. Viven solo en el llavero.
enum ServiceKey {
    static func value(for service: TransferService) -> String? {
        guard let account = service.keyAccount else { return nil }
        let key = Keychain.load(account: account)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    /// Devuelve false si el llavero no lo guardó (o no lo borró).
    @discardableResult
    static func save(_ key: String?, for service: TransferService) -> Bool {
        guard let account = service.keyAccount else { return true }
        let clean = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard clean.isEmpty ? Keychain.delete(account: account) : Keychain.save(clean, account: account) else { return false }
        UserDefaults.standard.removeObject(forKey: stateKey(service))
        return true
    }

    private static func stateKey(_ service: TransferService) -> String { "service.keyState." + service.rawValue }

    /// Lo último que dijo el servicio de la llave guardada. Nil si todavía no contesta.
    static func state(for service: TransferService) -> KeyState? {
        UserDefaults.standard.string(forKey: stateKey(service)).flatMap(KeyState.init)
    }

    /// Le pregunta al servicio si acepta la llave.
    static func ask(_ key: String, _ service: TransferService) async -> KeyState {
        #if DEBUG
        if Demo.isOn, let answer = Demo.keyAnswer { return answer }
        #endif
        guard let request = service.keyCheck(key) else { return .unknown }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return .unknown }
        return KeyState(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Comprueba una llave nueva y la guarda, salvo que el servicio la rechace. Para saber si el llavero la guardó,
    /// comparar después con `value(for:)`.
    static func saveChecked(_ key: String, for service: TransferService) async -> KeyState {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = await ask(clean, service)
        if answer != .rejected {
            if save(clean, for: service) { remember(answer, service) }
        }
        return answer
    }

    /// Comprueba la llave ya guardada. Una rechazada no se vuelve a probar sola: 1fichier bloquea a quien insiste.
    static func recheck(_ service: TransferService) async {
        guard let key = value(for: service) else { return }
        let answer = await ask(key, service)
        if value(for: service) == key { remember(answer, service) }
    }

    /// Solo se recuerda una respuesta clara; si no la hubo, se prueba de nuevo otro día.
    private static func remember(_ answer: KeyState, _ service: TransferService) {
        if answer != .unknown { UserDefaults.standard.set(answer.rawValue, forKey: stateKey(service)) }
    }

    static func removeAll() {
        for service in TransferService.allCases { save(nil, for: service) }
    }
}

/// Los servicios a los que se puede enviar un archivo, y cómo está cada uno.
struct ServicesView: View {
    @State private var status: [TransferService: String] = [:]

    var body: some View {
        Form {
            Section {
                ForEach(TransferService.allCases) { service in
                    NavigationLink { TransferServiceView(service: service) } label: {
                        LabeledContent { Text(status[service] ?? "") } label: { Text(verbatim: service.title) }
                    }
                }
            } footer: {
                Text("Gofile y 1fichier funcionan sin cuenta. Aquí conectas las tuyas y eliges la carpeta de Google Drive y OneDrive.")
            }
        }
        .navigationTitle("Servicios conectados")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .task {
            // Las llaves guardadas antes de que T-Box las comprobara.
            for service in TransferService.allCases where ServiceKey.value(for: service) != nil && ServiceKey.state(for: service) == nil {
                await ServiceKey.recheck(service)
            }
            reload()
        }
    }

    private func reload() {
        status = Dictionary(uniqueKeysWithValues: TransferService.allCases.map { ($0, Self.statusText($0)) })
    }

    static func statusText(_ service: TransferService) -> String {
        if service.signInProvider != nil { return CloudAccess.pass(for: service) == nil ? L("Sin conectar") : L("Conectado") }
        guard ServiceKey.value(for: service) != nil else { return service.needsKey ? L("Falta la API key") : L("Sin cuenta") }
        switch ServiceKey.state(for: service) {
        case .accepted: return L("Conectado")
        case .rejected: return L("API key no válida")
        case .unknown, nil: return L("Sin comprobar")
        }
    }
}

/// Todo lo que se configura de un servicio al que TorBox sube archivos: la API key, o la conexión y la carpeta.
struct TransferServiceView: View {
    let service: TransferService
    @State private var hasKey = false
    @State private var askKey = false
    @State private var keyText = ""
    @State private var checking = false
    @State private var failure: String?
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
                let key = keyText
                keyText = ""
                if !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Task { await add(key) } }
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

    private func add(_ key: String) async {
        failure = nil
        checking = true
        defer { checking = false; reload() }
        let answer = await ServiceKey.saveChecked(key, for: service)
        if answer != .rejected, ServiceKey.value(for: service) != key.trimmingCharacters(in: .whitespacesAndNewlines) {
            failure = L("El iPhone no pudo guardar la API key. Inténtalo de nuevo.")
            return
        }
        switch answer {
        case .accepted: break
        case .rejected: failure = String(format: L("%@ no acepta esa API key, así que no se guardó. Revisa que la copiaste completa."), service.title)
        case .unknown: failure = notChecked
        }
    }

    private func recheck() async {
        failure = nil
        checking = true
        await ServiceKey.recheck(service)
        checking = false
        if ServiceKey.state(for: service) == nil { failure = notChecked }
        reload()
    }

    private var notChecked: String {
        String(format: L("La API key quedó guardada, pero %@ no contestó si es válida."), service.title)
    }

    private var keySection: some View {
        Section {
            if checking {
                HStack { ProgressView(); Text("Comprobando…").foregroundStyle(.secondary) }
            } else if hasKey {
                LabeledContent("API key", value: ServiceKey.state(for: service) == .rejected ? L("No válida") : ServicesView.statusText(service))
                if ServiceKey.state(for: service) != .accepted {
                    Button("Comprobar de nuevo") { Task { await recheck() } }
                }
                Button("Quitar la API key", role: .destructive) {
                    failure = ServiceKey.save(nil, for: service) ? nil : L("El iPhone no pudo borrar la API key. Inténtalo de nuevo.")
                    reload()
                }
            } else {
                Button("Agregar API key") { askKey = true }
                if let page = service.keyPage {
                    Link(destination: page) { Label(String(format: L("Buscar mi API key en %@"), service.title), systemImage: "safari") }
                }
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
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
                Text(String(format: L("Se guarda en el llavero del iPhone. T-Box la comprueba con %@ y la manda a TorBox solo al enviar un archivo."), service.title))
            }
        }
    }

    private var connectionSection: some View {
        Section {
            if let pass {
                LabeledContent("Conexión", value: String(format: L("Hasta las %@"), pass.expires.formatted(date: .omitted, time: .shortened)))
                Button("Desconectar", role: .destructive) {
                    failure = CloudAccess.disconnect([service]) ? nil : L("El iPhone no pudo borrar el permiso. Inténtalo de nuevo.")
                    reload()
                }
            } else {
                Button("Conectar") { failure = nil; connecting = true }
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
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
