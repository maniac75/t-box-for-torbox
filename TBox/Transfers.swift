import Foundation

/// Servicios a los que TorBox puede subir un archivo. Gofile y 1fichier no piden cuenta; Pixeldrain pide
/// la API key de la cuenta del usuario.
enum TransferService: String, CaseIterable, Identifiable {
    case gofile, onefichier = "1fichier", pixeldrain

    var id: String { rawValue }
    var title: String {
        switch self {
        case .gofile: return "Gofile"
        case .onefichier: return "1fichier"
        case .pixeldrain: return "Pixeldrain"
        }
    }
    /// El servicio no acepta envíos sin la API key de una cuenta propia.
    var needsKey: Bool { self == .pixeldrain }
    var path: String { "integration/" + rawValue }
    /// 1fichier no recibe archivos de más de 2 GB.
    var maxBytes: Int64? { self == .onefichier ? 2_147_483_647 : nil }

    func accepts(size: Int64) -> Bool { maxBytes.map { size <= $0 } ?? true }

    static func named(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "—" }
        return TransferService(rawValue: raw.lowercased())?.title ?? raw.prefix(1).uppercased() + raw.dropFirst()
    }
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
    /// `pixeldrainKey` solo va en los envíos a Pixeldrain.
    static func body(kind: ItemKind, id: Int, fileID: Int?, pixeldrainKey: String? = nil) -> [String: Any] {
        var body: [String: Any] = ["id": id, "zip": fileID == nil, "type": kind == .torrent ? "torrent" : "webdownload"]
        if let fileID { body["file_id"] = fileID }
        if let pixeldrainKey, !pixeldrainKey.isEmpty { body["pixeldrain_token"] = pixeldrainKey }
        return body
    }
}

extension TorBoxAPI {
    /// Pide a TorBox que suba un archivo a otro servicio. Devuelve el número del envío.
    func startTransfer(_ service: TransferService, kind: ItemKind, id: Int, fileID: Int?, key: String? = nil) async throws -> Int? {
        let body = try JSONSerialization.data(withJSONObject: TransferRules.body(
            kind: kind, id: id, fileID: fileID, pixeldrainKey: service.needsKey ? key : nil))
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
