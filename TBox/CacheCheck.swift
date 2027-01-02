import Foundation

/// Saca de un magnet el identificador (hash) con que TorBox reconoce el torrent.
enum MagnetHash {
    /// Hash btih en hexadecimal y minúsculas. Acepta los dos formatos de magnet: 40 caracteres
    /// hexadecimales o 32 en base32. nil si el magnet no lo trae.
    static func extract(_ magnet: String) -> String? {
        let lower = magnet.lowercased()
        guard let start = lower.range(of: "urn:btih:") else { return nil }
        let raw = String(lower[start.upperBound...].prefix { $0 != "&" && $0 != "?" && $0 != "#" })
        if raw.count == 40, raw.allSatisfy(\.isHexDigit) { return raw }
        if raw.count == 32 { return base32ToHex(raw) }
        return nil
    }

    /// Base32 (RFC 4648, sin relleno) a hexadecimal. nil si trae un carácter que no corresponde.
    static func base32ToHex(_ text: String) -> String? {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")
        var bits = 0, value = 0
        var bytes: [UInt8] = []
        for ch in text.lowercased() {
            guard let index = alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | index
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8((value >> bits) & 0xFF))
            }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

/// Un torrent que TorBox ya tiene guardado (respuesta de torrents/checkcached en formato lista).
private struct CachedHit: Decodable {
    let hash: String?

    enum CodingKeys: String, CodingKey { case hash }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hash = c.flexString(.hash)
    }
}

extension TorBoxAPI {
    /// Cuántos hashes se consultan por vez, para que la dirección no quede demasiado larga.
    static let cacheBatch = 100

    /// De los hashes pedidos, cuáles ya están guardados en TorBox (se agregan y quedan listos al instante).
    /// TorBox devuelve solo los que tiene: los demás no aparecen en la respuesta.
    func cachedHashes(_ hashes: [String]) async throws -> Set<String> {
        try await cachedHashes(hashes, path: "torrents/checkcached")
    }

    /// Lo mismo para cualquiera de las rutas checkcached. Pregunta por tandas hasta cubrirlos todos;
    /// si una falla, lanza el error: de esos no se sabe nada.
    func cachedHashes(_ hashes: [String], path: String) async throws -> Set<String> {
        var found = Set<String>()
        for start in stride(from: 0, to: hashes.count, by: Self.cacheBatch) {
            var query = hashes[start..<min(start + Self.cacheBatch, hashes.count)].map { URLQueryItem(name: "hash", value: $0) }
            query.append(URLQueryItem(name: "format", value: "list"))
            query.append(URLQueryItem(name: "list_files", value: "false"))
            let data = try await sendRequest(path, query: query)
            let hits = try decodeEnvelope([CachedHit].self, from: data) ?? []
            found.formUnion(hits.compactMap { $0.hash?.lowercased() })
        }
        return found
    }
}
