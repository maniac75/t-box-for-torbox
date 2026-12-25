import Foundation

/// El idioma que hablan los Chromecast y los televisores con Google Cast, sin el paquete de Google:
/// mensajes cortos con texto JSON, cada uno precedido por su largo, sobre una conexión cifrada al puerto 8009.
/// Aquí solo está el armado y la lectura de mensajes; la red está en `CastManager`.
enum CastWire {
    static let sender = "sender-0"
    static let receiver = "receiver-0"
    /// El reproductor que traen todos los equipos con Google Cast.
    static let mediaReceiverApp = "CC1AD845"
    /// Un mensaje nunca pasa de 64 KB.
    static let maxFrame = 65_536

    enum Channel {
        static let connection = "urn:x-cast:com.google.cast.tp.connection"
        static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
        static let receiver = "urn:x-cast:com.google.cast.receiver"
        static let media = "urn:x-cast:com.google.cast.media"
    }

    struct Message: Equatable {
        var source: String
        var destination: String
        var namespace: String
        var payload: String
    }

    // MARK: Escribir

    static func varint(_ value: UInt64) -> Data {
        var v = value
        var out = Data()
        while v >= 0x80 {
            out.append(UInt8(v & 0x7F) | 0x80)
            v >>= 7
        }
        out.append(UInt8(v))
        return out
    }

    private static func field(_ number: UInt8, _ text: String) -> Data {
        let bytes = Data(text.utf8)
        var out = Data([number << 3 | 2])
        out.append(varint(UInt64(bytes.count)))
        out.append(bytes)
        return out
    }

    /// El cuerpo de un mensaje, sin el largo delante.
    static func body(_ m: Message) -> Data {
        var out = Data([0x08, 0x00])            // versión del protocolo: 0
        out.append(field(2, m.source))
        out.append(field(3, m.destination))
        out.append(field(4, m.namespace))
        out.append(contentsOf: [0x28, 0x00])    // el contenido es texto
        out.append(field(6, m.payload))
        return out
    }

    /// El mensaje listo para enviar: cuatro bytes con el largo y después el cuerpo.
    static func frame(_ m: Message) -> Data {
        let content = body(m)
        let n = UInt32(content.count)
        var out = Data([UInt8(n >> 24 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)])
        out.append(content)
        return out
    }

    static func frame(to destination: String, _ namespace: String, _ json: [String: Any]) -> Data {
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8)
        return frame(Message(source: sender, destination: destination, namespace: namespace,
                             payload: String(decoding: data, as: UTF8.self)))
    }

    // MARK: Leer

    enum FrameError: Error { case tooLong }

    /// Saca del principio de `buffer` un mensaje completo, si ya llegó entero.
    static func takeFrame(from buffer: inout Data) throws -> Data? {
        guard buffer.count >= 4 else { return nil }
        let head = [UInt8](buffer.prefix(4))
        let length = Int(head[0]) << 24 | Int(head[1]) << 16 | Int(head[2]) << 8 | Int(head[3])
        guard length <= maxFrame else { throw FrameError.tooLong }
        guard buffer.count >= 4 + length else { return nil }
        let start = buffer.startIndex + 4
        let content = Data(buffer[start..<(start + length)])
        buffer = Data(buffer[(start + length)...])
        return content
    }

    static func decode(_ body: Data) -> Message? {
        let bytes = [UInt8](body)
        var i = 0
        var m = Message(source: "", destination: "", namespace: "", payload: "")

        func readVarint() -> UInt64? {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while i < bytes.count, shift < 64 {
                let b = bytes[i]
                i += 1
                result |= UInt64(b & 0x7F) << shift
                if b & 0x80 == 0 { return result }
                shift += 7
            }
            return nil
        }

        while i < bytes.count {
            guard let tag = readVarint() else { return nil }
            let number = tag >> 3
            switch tag & 7 {
            case 0:
                guard readVarint() != nil else { return nil }
            case 1:
                i += 8
            case 5:
                i += 4
            case 2:
                guard let n = readVarint(), n <= UInt64(bytes.count - i) else { return nil }
                let text = String(decoding: bytes[i..<(i + Int(n))], as: UTF8.self)
                i += Int(n)
                switch number {
                case 2: m.source = text
                case 3: m.destination = text
                case 4: m.namespace = text
                case 6: m.payload = text
                default: break
                }
            default:
                return nil
            }
            guard i <= bytes.count else { return nil }
        }
        return m.namespace.isEmpty ? nil : m
    }

    // MARK: Lo que dice el equipo

    struct ReceiverStatus: Equatable {
        /// Dirección del reproductor dentro del equipo, si el reproductor de video está abierto.
        var transportID: String?
        var sessionID: String?
        var volume: Double?
        var muted: Bool?
    }

    struct MediaStatus: Equatable {
        var sessionID: Int?
        /// PLAYING, PAUSED, BUFFERING o IDLE.
        var state: String?
        var position: Double?
        var duration: Double?
        /// Por qué quedó en IDLE: FINISHED, CANCELLED, INTERRUPTED o ERROR.
        var idleReason: String?
        /// La marca que T-Box puso al mandar el video, para reconocerlo como propio al volver.
        var mark: String?
    }

    enum Event: Equatable {
        case ping
        case pong
        case closed
        case receiver(ReceiverStatus)
        case media(MediaStatus)
        /// El equipo no tiene nada reproduciéndose.
        case noMedia
        case launchFailed
        /// El equipo rechazó una carga; trae el número del pedido rechazado, si lo informa.
        case loadFailed(Int?)
        case other
    }

    static func event(_ m: Message) -> Event {
        guard let json = try? JSONSerialization.jsonObject(with: Data(m.payload.utf8)) as? [String: Any],
              let type = json["type"] as? String else { return .other }
        switch type {
        case "PING": return .ping
        case "PONG": return .pong
        case "CLOSE": return .closed
        case "LAUNCH_ERROR": return .launchFailed
        // LOAD_CANCELLED no es un rechazo: otra carga la reemplazó.
        case "LOAD_FAILED", "INVALID_REQUEST":
            return m.namespace == Channel.media ? .loadFailed((json["requestId"] as? NSNumber)?.intValue) : .other
        case "RECEIVER_STATUS":
            let status = json["status"] as? [String: Any] ?? [:]
            var out = ReceiverStatus()
            if let volume = status["volume"] as? [String: Any] {
                out.volume = (volume["level"] as? NSNumber)?.doubleValue
                out.muted = volume["muted"] as? Bool
            }
            let apps = status["applications"] as? [[String: Any]] ?? []
            if let app = apps.first(where: { $0["appId"] as? String == mediaReceiverApp }) {
                out.transportID = app["transportId"] as? String
                out.sessionID = app["sessionId"] as? String
            }
            return .receiver(out)
        case "MEDIA_STATUS":
            guard let first = (json["status"] as? [[String: Any]])?.first else { return .noMedia }
            var out = MediaStatus()
            out.sessionID = (first["mediaSessionId"] as? NSNumber)?.intValue
            out.state = first["playerState"] as? String
            out.position = (first["currentTime"] as? NSNumber)?.doubleValue
            out.idleReason = first["idleReason"] as? String
            if let media = first["media"] as? [String: Any] {
                out.duration = (media["duration"] as? NSNumber)?.doubleValue
                out.mark = (media["customData"] as? [String: Any])?["tbox"] as? String
            }
            return .media(out)
        default:
            return .other
        }
    }

    // MARK: Qué formato decirle al equipo

    /// Los tipos de contenido a probar para un archivo, en orden. Los MKV se anuncian primero como MP4,
    /// que es como más equipos los aceptan; si el equipo lo rechaza se prueba el siguiente.
    static func contentTypes(forFile name: String) -> [String] {
        switch (name as NSString).pathExtension.lowercased() {
        case "mp4", "m4v", "mov": return ["video/mp4"]
        case "mkv": return ["video/mp4", "video/x-matroska"]
        case "webm": return ["video/webm"]
        case "m3u8": return ["application/x-mpegURL"]
        case "ts": return ["video/mp2t", "video/mp4"]
        case "avi": return ["video/x-msvideo", "video/mp4"]
        case "mp3": return ["audio/mpeg"]
        case "m4a", "aac": return ["audio/mp4"]
        case "flac": return ["audio/flac"]
        case "ogg", "oga", "opus": return ["audio/ogg"]
        case "wav": return ["audio/wav"]
        default: return ["video/mp4"]
        }
    }

    static func loadRequest(url: URL, title: String, contentType: String, startAt: Double, requestID: Int,
                            mark: String = "") -> [String: Any] {
        [
            "type": "LOAD",
            "requestId": requestID,
            "autoplay": true,
            "currentTime": max(startAt, 0),
            "media": [
                "contentId": url.absoluteString,
                "contentType": contentType,
                "streamType": "BUFFERED",
                "metadata": ["metadataType": 0, "title": title],
                "customData": ["tbox": mark]
            ] as [String: Any]
        ]
    }
}
