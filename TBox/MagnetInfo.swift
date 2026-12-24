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

private struct CachedWebHit: Decodable {
    let hash: String?
    enum CodingKeys: String, CodingKey { case hash }
    init(from decoder: Decoder) throws {
        hash = try decoder.container(keyedBy: CodingKeys.self).flexString(.hash)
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
        guard !hashes.isEmpty else { return [] }
        var query = hashes.prefix(100).map { URLQueryItem(name: "hash", value: $0) }
        query.append(URLQueryItem(name: "format", value: "list"))
        query.append(URLQueryItem(name: "list_files", value: "false"))
        let data = try await sendRequest("webdl/checkcached", query: query)
        let hits = try decodeEnvelope([CachedWebHit].self, from: data) ?? []
        return Set(hits.compactMap { $0.hash?.lowercased() })
    }
}
