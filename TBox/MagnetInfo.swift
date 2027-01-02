import Foundation
import CryptoKit

/// Lo que trae un torrent antes de agregarlo (torrents/torrentinfo): nombre, tamaño y archivos.
struct MagnetInfo: Decodable, Equatable {
    struct File: Decodable, Equatable, Identifiable {
        let name: String
        let size: Int64
        var id: String { name }
        /// Solo el nombre, sin las carpetas.
        var shortName: String { name.split(separator: "/").last.map(String.init) ?? name }
        var ext: String { (shortName as NSString).pathExtension.lowercased() }

        enum CodingKeys: String, CodingKey { case name, size }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.flexString(.name) ?? "archivo"
            size = c.flexInt64(.size) ?? 0
        }
    }

    let name: String?
    let size: Int64
    let seeds: Int?
    let peers: Int?
    let files: [File]

    enum CodingKeys: String, CodingKey { case name, size, seeds, peers, files }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.flexString(.name)
        files = (try? c.decodeIfPresent([File].self, forKey: .files)) ?? []
        // Si TorBox no manda el total, es la suma de los archivos.
        size = c.flexInt64(.size) ?? files.reduce(0) { $0 + $1.size }
        seeds = c.flexInt(.seeds)
        peers = c.flexInt(.peers)
    }
}

extension MagnetInfo {
    /// true si TorBox contestó que no tiene los datos. false si no se le pudo preguntar (sin red, TorBox caído…):
    /// ahí hay que decir el motivo.
    static func wasNotFound(_ error: Error) -> Bool {
        if case APIError.decoding = error { return true }
        return TorBoxAPI.isRefusal(error)
    }
}

/// Lo que está escrito o elegido en la hoja Agregar, cuando llega algo más o cuando se termina de enviar.
enum AddDraft {
    /// Lo que identifica a un enlace: en un magnet, su hash (el nombre y los trackers pueden cambiar).
    private static func identity(_ link: ParsedLink) -> String { MagnetHash.extract(link.value) ?? link.value }

    /// Suma `new` a lo que ya hay, sin repetir los enlaces que ya están.
    static func adding(_ new: String, to text: String) -> String {
        guard !new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return new }
        var seen = Set(LinkParser.parse(text).links.map(identity))
        let lines = new.components(separatedBy: .newlines).filter { line in
            let links = LinkParser.parse(line).links.map(identity)
            guard !links.isEmpty else { return !line.trimmingCharacters(in: .whitespaces).isEmpty }
            // Se recorren todos: basta uno nuevo para que la línea entre.
            return links.filter { seen.insert($0).inserted }.count > 0
        }
        return ([text.trimmingCharacters(in: .newlines)] + lines).joined(separator: "\n")
    }

    /// Saca del texto los enlaces ya enviados (`sent` son sus `value`). Lo que falló, lo no reconocido y lo que
    /// se escribió mientras se enviaba se queda.
    static func removing(_ sent: Set<String>, from text: String) -> String {
        text.components(separatedBy: .newlines).compactMap { line in
            let left = line.components(separatedBy: .whitespaces).filter { token in
                !token.isEmpty && !LinkParser.parse(token).links.contains { sent.contains($0.value) }
            }
            return left.isEmpty ? nil : left.joined(separator: " ")
        }.joined(separator: "\n")
    }

    /// Suma archivos sin repetir el mismo. Dos con igual nombre y distinto contenido son dos.
    static func adding(_ new: [URL], to files: [URL]) -> [URL] {
        new.reduce(into: files) { all, url in
            let repeated = all.contains {
                $0 == url || ($0.lastPathComponent == url.lastPathComponent
                              && FileManager.default.contentsEqual(atPath: $0.path, andPath: url.path))
            }
            if !repeated { all.append(url) }
        }
    }
}

/// Arma el magnet de un torrent a partir de su hash. No depende de TorBox: sirve también para lo que
/// ya está guardado (TorBox no exporta el magnet de esas descargas).
enum MagnetLink {
    static func build(hash: String, name: String?) -> String? {
        let clean = hash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (clean.count == 40 || clean.count == 64), clean.allSatisfy(\.isHexDigit) else { return nil }
        var magnet = "magnet:?xt=urn:btih:" + clean
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        if let name, !name.isEmpty, name.lowercased() != clean,
           let encoded = name.addingPercentEncoding(withAllowedCharacters: allowed) {
            magnet += "&dn=" + encoded
        }
        return magnet
    }
}

/// El identificador con que TorBox reconoce un enlace web: el MD5 del enlace tal como se envía.
enum WebHash {
    static func make(_ link: String) -> String {
        Insecure.MD5.hash(data: Data(link.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension TorBoxAPI {
    /// Nombre, tamaño y archivos de un torrent sin agregarlo. TorBox lo busca en la red: puede tardar
    /// o no encontrarlo (entonces lanza un error y se puede agregar igual).
    func magnetInfo(hash: String) async throws -> MagnetInfo {
        let data = try await sendRequest("torrents/torrentinfo", query: [
            URLQueryItem(name: "hash", value: hash),
            URLQueryItem(name: "timeout", value: "30")
        ], auth: false, timeout: 50)   // sin API key; la primera vez TorBox puede tardar cerca de medio minuto
        guard let info = try decodeEnvelope(MagnetInfo.self, from: data) else { throw APIError.decoding("torrentinfo") }
        return info
    }

    /// De los enlaces web pedidos (por su hash), cuáles ya están guardados en TorBox.
    func cachedWebHashes(_ hashes: [String]) async throws -> Set<String> {
        try await cachedHashes(hashes, path: "webdl/checkcached")
    }
}
