import Foundation

/// Servicios a los que TorBox puede subir un archivo. Gofile y 1fichier funcionan sin cuenta o con la API key
/// de una; Pixeldrain siempre pide la API key; Google Drive y OneDrive, entrar en la cuenta (ver `CloudPass`).
enum TransferService: String, CaseIterable, Identifiable {
    case gofile, onefichier = "1fichier", pixeldrain, googledrive, onedrive

    var id: String { rawValue }
    var title: String {
        switch self {
        case .gofile: return "Gofile"
        case .onefichier: return "1fichier"
        case .pixeldrain: return "Pixeldrain"
        case .googledrive: return "Google Drive"
        case .onedrive: return "OneDrive"
        }
    }
    /// El servicio no acepta envíos sin la API key de una cuenta propia.
    var needsKey: Bool { self == .pixeldrain }
    /// El campo del envío donde TorBox espera la llave o el permiso de la cuenta.
    var keyField: String? {
        switch self {
        case .gofile: return "gofile_token"
        case .onefichier: return "onefichier_token"
        case .pixeldrain: return "pixeldrain_token"
        case .googledrive: return "google_token"
        case .onedrive: return "onedrive_token"
        }
    }
    /// Dónde se guarda en el llavero la API key de los servicios que la usan. Nil en los que se entra con la cuenta.
    var keyAccount: String? {
        switch self {
        case .gofile: return "gofile_api_key"
        case .onefichier: return "onefichier_api_key"
        case .pixeldrain: return "pixeldrain_api_key"
        case .googledrive, .onedrive: return nil
        }
    }
    /// La página del servicio donde está su API key.
    var keyPage: URL? {
        switch self {
        case .gofile: return URL(string: "https://gofile.io/myProfile")
        case .onefichier: return URL(string: "https://1fichier.com/console/params.pl")
        case .pixeldrain: return URL(string: "https://pixeldrain.com/user/api_keys")
        case .googledrive, .onedrive: return nil
        }
    }
    /// Cómo llama TorBox a la cuenta en la que hay que entrar. Nil si no hay que entrar en ninguna.
    var signInProvider: String? {
        switch self {
        case .googledrive: return "google"
        case .onedrive: return "onedrive"
        case .gofile, .onefichier, .pixeldrain: return nil
        }
    }
    /// La página de TorBox que lleva a la entrada de Google o Microsoft.
    var signInURL: URL? {
        signInProvider.flatMap { URL(string: "https://api.torbox.app/v1/api/integration/oauth/" + $0) }
    }
    var path: String { "integration/" + rawValue }
    /// 1fichier no recibe archivos de más de 2 GB.
    var maxBytes: Int64? { self == .onefichier ? 2_147_483_647 : nil }

    func accepts(size: Int64) -> Bool { maxBytes.map { size <= $0 } ?? true }

    static func named(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "—" }
        // Google Drive puede venir como «googledrive», «google_drive» o «google».
        let name = raw.lowercased().replacingOccurrences(of: "_", with: "")
        if name == "google" { return TransferService.googledrive.title }
        return TransferService(rawValue: name)?.title ?? raw.prefix(1).uppercased() + raw.dropFirst()
    }
}

/// Lo que se sabe de una API key guardada.
enum KeyState: String {
    case accepted, rejected, unknown

    /// Solo un 401 dice que la llave está mala: un límite, un permiso que falta o un servicio caído no lo prueban.
    init(status: Int) {
        switch status {
        case 200..<300: self = .accepted
        case 401: self = .rejected
        default: self = .unknown
        }
    }
}

extension TransferService {
    /// La pregunta más simple que cada servicio contesta solo con una API key buena. Nil en los que se entra con la cuenta.
    func keyCheck(_ key: String) -> URLRequest? {
        func request(_ address: String, _ authorization: String) -> URLRequest? {
            guard let url = URL(string: address) else { return nil }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
            return request
        }
        switch self {
        case .gofile: return request("https://api.gofile.io/accounts/getid", "Bearer " + key)
        case .onefichier:
            var ask = request("https://api.1fichier.com/v1/user/info.cgi", "Bearer " + key)
            ask?.httpMethod = "POST"
            ask?.setValue("application/json", forHTTPHeaderField: "Content-Type")
            ask?.httpBody = Data("{}".utf8)
            return ask
        case .pixeldrain: return request("https://pixeldrain.com/api/user", "Basic " + Data((":" + key).utf8).base64EncodedString())
        case .googledrive, .onedrive: return nil
        }
    }
}

/// El permiso que Google o Microsoft le dan a TorBox para subir a la nube de la persona.
/// TorBox no lo guarda: lo deja en la dirección de su página final y hay que mandarlo en cada envío.
/// Dura cerca de una hora y no se puede renovar desde la app, así que al vencer se entra de nuevo.
struct CloudPass: Codable, Equatable {
    let token: String
    let expires: Date

    /// Lo que se supone que dura si el servicio no lo dice.
    static let usualLife: TimeInterval = 55 * 60
    /// Con menos de este tiempo ya no se usa: TorBox puede tardar un poco en empezar a subir.
    static let margin: TimeInterval = 120

    init(token: String, expires: Date) {
        self.token = token
        self.expires = expires
    }

    /// Lee el permiso de la página final de TorBox. Nil si `url` es cualquier otra página o es de otro servicio.
    init?(finalPage url: URL, for service: TransferService, now: Date = Date()) {
        guard let provider = service.signInProvider,
              url.scheme == "https", ["torbox.app", "www.torbox.app"].contains(url.host ?? ""),
              url.path == "/oauth/\(provider)/success",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        // TorBox escribe «None» en lo que el servicio no mandó.
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty || $0 == "None" ? nil : $0 }
        }
        guard let token = value("token") else { return nil }
        self.token = token
        if let seconds = value("expires_in").flatMap(Double.init), seconds > 0 {
            expires = now.addingTimeInterval(seconds)
        } else if let at = value("expires_at").flatMap(Double.init), at > 0 {
            expires = Date(timeIntervalSince1970: at)
        } else {
            expires = now.addingTimeInterval(Self.usualLife)
        }
    }

    func isValid(at now: Date = Date()) -> Bool { expires.timeIntervalSince(now) > Self.margin }
}

/// Un envío de TorBox a otro servicio (integration/jobs).
struct TransferJob: Decodable, Identifiable, Equatable {
    let id: Int
    let status: String
    let detail: String?
    let progress: Double
    let downloadURL: String?
    let integration: String?
    let fileName: String?
    let createdAt: String?
    /// El hash de la descarga de la que salió el archivo; sirve para ponerle nombre cuando TorBox no manda uno.
    let hash: String?

    enum CodingKeys: String, CodingKey { case id, status, detail, progress, download_url, integration, file_name, created_at, hash }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.flexInt(.id) ?? 0
        status = (c.flexString(.status) ?? "").lowercased()
        detail = c.flexString(.detail)
        progress = min(max(c.flexDouble(.progress) ?? 0, 0), 1)
        downloadURL = c.flexString(.download_url)
        integration = c.flexString(.integration)
        fileName = c.flexString(.file_name)
        createdAt = c.flexString(.created_at)
        hash = c.flexString(.hash)?.lowercased()
    }

    /// TorBox no encontró el archivo: la descarga venció o ya no está guardada.
    var fileIsGone: Bool { isFailed && (detail ?? "").lowercased().contains("failed to get file") }

    /// TorBox manda el nombre con su carpeta ("Carpeta/archivo.mp4"); aquí va solo el archivo.
    var shortName: String? {
        guard let last = fileName?.split(separator: "/").last, !last.isEmpty else { return nil }
        return String(last)
    }

    var isDone: Bool { status == "completed" }
    var isFailed: Bool { status == "failed" }
    var isActive: Bool { !isDone && !isFailed }
    /// El enlace final, solo cuando el envío terminó y es una dirección web de verdad.
    var link: URL? {
        guard isDone, let s = downloadURL, let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { return nil }
        return url
    }
}

enum TransferRules {
    /// El cuerpo que espera TorBox para subir un archivo de una descarga.
    /// Sin `fileID` se sube la descarga completa como un .zip.
    /// `key` (API key o permiso) va en el campo propio de cada servicio, y solo si la hay.
    static func body(kind: ItemKind, id: Int, fileID: Int?, service: TransferService = .gofile, key: String? = nil) -> [String: Any] {
        var body: [String: Any] = ["id": id, "zip": fileID == nil, "type": kind == .torrent ? "torrent" : "webdownload"]
        if let fileID { body["file_id"] = fileID }
        if let field = service.keyField, let key, !key.isEmpty { body[field] = key }
        return body
    }
}

extension TorBoxAPI {
    /// Pide a TorBox que suba un archivo a otro servicio. Devuelve el número del envío.
    func startTransfer(_ service: TransferService, kind: ItemKind, id: Int, fileID: Int?, key: String? = nil) async throws -> Int? {
        let body = try JSONSerialization.data(withJSONObject: TransferRules.body(
            kind: kind, id: id, fileID: fileID, service: service, key: key))
        let data = try await sendJSON(service.path, method: "POST", body: body)
        return try decodeEnvelope(JSONValue.self, from: data)?["job_id"]?.intValue
    }

    /// Los envíos de la cuenta, el más nuevo primero.
    func transferJobs() async throws -> [TransferJob] {
        let data = try await sendRequest("integration/jobs")
        return (try decodeEnvelope([TransferJob].self, from: data) ?? []).sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
    }

    func cancelTransfer(id: Int) async throws {
        let data = try await sendJSON("integration/job/\(id)", method: "DELETE", body: nil)
        _ = try decodeEnvelope(JSONValue.self, from: data)
    }
}
