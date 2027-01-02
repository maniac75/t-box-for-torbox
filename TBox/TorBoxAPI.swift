import Foundation

enum APIError: LocalizedError {
    case noKey
    case http(Int, String?)
    case api(String)
    case decoding(String)
    case invalidLink

    var errorDescription: String? {
        switch self {
        case .noKey: return L("Falta la API key de TorBox.")
        case .http(let code, let msg):
            if code == 403 || code == 401 { return String(format: L("TorBox rechazó la autenticación (%d). Revisa tu API key."), code) }
            return msg ?? String(format: L("Error HTTP %d."), code)
        case .api(let msg): return msg
        case .decoding(let msg): return L("Respuesta inesperada de TorBox: ") + msg
        case .invalidLink: return L("TorBox no devolvió un enlace válido.")
        }
    }
}

/// Cliente de la API de TorBox (https://api.torbox.app/v1/api).
/// Al ser una app nativa, no está sujeta a CORS: habla directo con TorBox, sin proxy.
final class TorBoxAPI: @unchecked Sendable {
    static let baseURL = "https://api.torbox.app/v1/api/"
    var apiKey: String?

    private let session: URLSession
    private let decoder = JSONDecoder()

    /// `configuration` solo la cambian las pruebas, para responder sin red.
    init(apiKey: String?, configuration: URLSessionConfiguration = .default) {
        self.apiKey = apiKey
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    /// Cancelar una petición no es un error que deba ver el usuario.
    /// Errores de red pasajeros: se reintentan solos en el siguiente refresco.
    static func isTransient(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        return [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .dnsLookupFailed].contains(e.code)
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let u = error as? URLError, u.code == .cancelled { return true }
        let ns = error as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }

    /// true si TorBox contestó que no (sin cupos, límite del plan…). false si el problema fue otro: la red,
    /// la sesión o una falla de TorBox.
    static func isRefusal(_ error: Error) -> Bool {
        switch error as? APIError {
        case .api: return true
        case .http(let code, _): return (400..<500).contains(code) && ![401, 403, 408, 429].contains(code)
        default: return false
        }
    }

    // MARK: Núcleo

    private func makeRequest(_ path: String,
                             method: String = "GET",
                             query: [URLQueryItem] = [],
                             body: Data? = nil,
                             contentType: String? = nil,
                             auth: Bool = true) throws -> URLRequest {
        guard var comps = URLComponents(string: Self.baseURL + path) else { throw APIError.invalidLink }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.invalidLink }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if auth {
            guard let key = apiKey, !key.isEmpty else { throw APIError.noKey }
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = body
        return req
    }

    private func send(_ req: URLRequest) async throws -> Data {
        let path = req.url?.path ?? "?"
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            if !Self.isCancellation(error) {
                Diagnostics.logNet("\(req.httpMethod ?? "GET") \(path)", error.localizedDescription)
            }
            throw error
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let env = try? decoder.decode(APIEnvelope<JSONValue>.self, from: data)
            Diagnostics.log("HTTP \(status) \(req.httpMethod ?? "GET") \(path): \(env?.error ?? "-") \(env?.detail ?? "")")
            throw APIError.http(status, env?.detail ?? env?.error)
        }
        return data
    }

    private func unwrap<T: Decodable>(_ type: T.Type, from data: Data) throws -> T? {
        let env: APIEnvelope<T>
        do { env = try decoder.decode(APIEnvelope<T>.self, from: data) }
        catch {
            Diagnostics.log("DECODE \(T.self): \(error)")
            throw APIError.decoding(String(describing: error))
        }
        if env.success == false {
            Diagnostics.log("API \(T.self): \(env.error ?? "-") \(env.detail ?? "")")
            throw APIError.api(env.detail ?? env.error ?? L("Error desconocido de TorBox."))
        }
        return env.data
    }

    /// Una respuesta que trae un texto para la persona en `detail`. Anota y lanza el rechazo.
    private func accepted(_ data: Data, fallback: String) throws -> APIEnvelope<JSONValue> {
        let env: APIEnvelope<JSONValue>
        do { env = try decoder.decode(APIEnvelope<JSONValue>.self, from: data) }
        catch {
            Diagnostics.log("DECODE answer: \(error)")
            throw APIError.decoding(String(describing: error))
        }
        if env.success == false {
            Diagnostics.log("API refused: \(env.error ?? "-") \(env.detail ?? "")")
            throw APIError.api(env.detail ?? env.error ?? fallback)
        }
        return env
    }

    /// Para las extensiones de esta clase en otros archivos: una consulta GET con la sesión de la cuenta.
    func sendRequest(_ path: String, query: [URLQueryItem] = [], auth: Bool = true,
                     timeout: TimeInterval? = nil) async throws -> Data {
        var req = try makeRequest(path, query: query, auth: auth)
        if let timeout { req.timeoutInterval = timeout }
        return try await send(req)
    }

    /// Para las extensiones de esta clase en otros archivos: una consulta con cuerpo JSON (o sin cuerpo).
    func sendJSON(_ path: String, method: String, body: Data?) async throws -> Data {
        try await send(makeRequest(path, method: method, body: body,
                                   contentType: body == nil ? nil : "application/json"))
    }

    /// Para las extensiones de esta clase en otros archivos: un formulario con archivos (multipart).
    func sendForm(_ path: String, form: MultipartForm) async throws -> Data {
        try await send(makeRequest(path, method: "POST", body: form.finalize(), contentType: form.contentType))
    }

    /// Para las extensiones de esta clase en otros archivos: saca `data` del sobre de TorBox.
    func decodeEnvelope<T: Decodable>(_ type: T.Type, from data: Data) throws -> T? {
        try unwrap(type, from: data)
    }

    // MARK: Usuario

    func me() async throws -> UserInfo {
        let data = try await send(makeRequest("user/me"))
        guard let user = try unwrap(UserInfo.self, from: data) else { throw APIError.decoding("sin datos de usuario") }
        return user
    }

    /// POST /user/addreferral?referral=… — solo cuando el usuario lo pide explícitamente.
    func addReferral(_ code: String) async throws -> String? {
        let req = try makeRequest("user/addreferral", method: "POST",
                                  query: [URLQueryItem(name: "referral", value: code)])
        let data = try await send(req)
        return try accepted(data, fallback: L("No se pudo agregar el código.")).detail
    }

    // MARK: Torrents

    /// TorBox entrega como máximo 1.000 por consulta: se piden páginas hasta traer todo.
    func items(_ kind: ItemKind) async throws -> [Torrent] {
        let pageSize = 1000
        var all: [Torrent] = []
        var seen = Set<Int>()
        for page in 0..<20 {   // tope de seguridad: 20.000 elementos
            let req = try makeRequest(kind.listPath, query: [
                URLQueryItem(name: "bypass_cache", value: "true"),
                URLQueryItem(name: "offset", value: String(page * pageSize)),
                URLQueryItem(name: "limit", value: String(pageSize))
            ])
            let data = try await send(req)
            let answer = try unwrap([Torrent].self, from: data)
            // No se sabe si TorBox manda null por una lista vacía o por un tropiezo: se anota para poder distinguirlo.
            if answer == nil, page == 0 { Diagnostics.logOnce("list.null.\(kind.rawValue)", "API \(kind.listPath): data was null, taken as an empty list") }
            let list = answer ?? []
            for var t in list where seen.insert(t.id).inserted {
                t.kind = kind
                all.append(t)
            }
            if list.count < pageSize { break }
        }
        return all
    }

    /// Un solo elemento por id, para seguir su avance sin traer toda la lista.
    func item(_ kind: ItemKind, id: Int) async throws -> Torrent {
        let req = try makeRequest(kind.listPath, query: [
            URLQueryItem(name: "bypass_cache", value: "true"),
            URLQueryItem(name: "id", value: String(id))
        ])
        let data = try await send(req)
        // Sin registro de diagnóstico: si TorBox responde otra cosa, el que llama vuelve a la lista completa.
        guard let env = try? decoder.decode(APIEnvelope<Torrent>.self, from: data), env.success != false,
              var item = env.data else { throw APIError.decoding("item") }
        item.kind = kind
        return item
    }

    func addMagnet(_ magnet: String, onlyIfCached: Bool) async throws -> CreateResult {
        var form = MultipartForm()
        form.addField("magnet", magnet)
        if onlyIfCached { form.addField("add_only_if_cached", "true") }
        return try await create("torrents/createtorrent", form: form, idKeys: ["torrent_id"])
    }

    /// Los .torrent van por el endpoint asíncrono: el síncrono da 502 con archivos grandes.
    /// TorBox responde de inmediato (data: null) y el torrent aparece en la lista al rato.
    func addTorrentFile(_ fileData: Data, filename: String, onlyIfCached: Bool) async throws -> CreateResult {
        var form = MultipartForm()
        form.addFile("file", filename: filename, mimeType: "application/x-bittorrent", data: fileData)
        if onlyIfCached { form.addField("add_only_if_cached", "true") }
        var r = try await create("torrents/asynccreatetorrent", form: form, idKeys: ["torrent_id"])
        r.async = true
        return r
    }

    /// Enlace http(s) a un archivo .torrent: se baja aquí (TorBox no acepta la URL del .torrent)
    /// y se sube como archivo.
    func addTorrentURL(_ link: String, onlyIfCached: Bool) async throws -> CreateResult {
        guard let url = URL(string: link) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 200
        // Un .torrent real empieza con "d" (diccionario bencode) y pesa poco.
        guard (200..<300).contains(status), data.count < 20 * 1024 * 1024, data.first == UInt8(ascii: "d") else {
            throw NSError(domain: "T-Box", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: L("Ese enlace no entregó un archivo .torrent válido.")])
        }
        let name = url.lastPathComponent.isEmpty ? "file.torrent" : url.lastPathComponent
        return try await addTorrentFile(data, filename: name, onlyIfCached: onlyIfCached)
    }

    private func create(_ path: String, form: MultipartForm, idKeys: [String]) async throws -> CreateResult {
        let req = try makeRequest(path, method: "POST", body: form.finalize(), contentType: form.contentType)
        return try await createResult(from: send(req), idKeys: idKeys)
    }

    private func createResult(from data: Data, idKeys: [String]) throws -> CreateResult {
        let env = try accepted(data, fallback: L("No se pudo agregar."))
        var r = CreateResult(message: env.detail)
        for k in idKeys { if let n = env.data?[k]?.intValue { r.itemID = n; break } }
        r.queuedID = env.data?["queued_id"]?.intValue
        return r
    }

    /// Operaciones documentadas: torrents → reannounce, resume, stop_seeding, delete; web downloads → delete.
    /// (TorBox no tiene «pause» para torrents.)
    func control(_ kind: ItemKind, id: Int, operation: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["operation": operation, kind.controlIDKey: id])
        let req = try makeRequest(kind.controlPath, method: "POST", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Renombra un torrent o una descarga web (el ítem debe estar listo).
    func rename(_ kind: ItemKind, id: Int, name: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [kind.controlIDKey: id, "name": name])
        let req = try makeRequest(kind.editPath, method: "PUT", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Reemplaza las etiquetas de un torrent o una descarga web (el ítem debe estar listo).
    func setTags(_ kind: ItemKind, id: Int, tags: [String]) async throws {
        let body = try JSONSerialization.data(withJSONObject: [kind.controlIDKey: id, "tags": tags])
        let req = try makeRequest(kind.editPath, method: "PUT", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Reporta una descarga al equipo de seguridad de TorBox. 409: ya hay un reporte pendiente de esa descarga.
    func report(_ kind: ItemKind, id: Int, reason: ReportReason, comment: String) async throws {
        let body = try JSONSerialization.data(
            withJSONObject: ReportRules.body(kind: kind, id: id, reason: reason, comment: comment))
        let req = try makeRequest("downloads/report", method: "POST", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    // MARK: Etiquetas de la cuenta (rutas tags/, TorBox v9.4)

    /// Todas las etiquetas de la cuenta, con cuántos elementos y cuánto pesan, en orden alfabético.
    func myTags() async throws -> [TagInfo] {
        let data = try await send(makeRequest("tags/mytags"))
        return try unwrap(TagList.self, from: data)?.sorted ?? []
    }

    /// Renombra la etiqueta en todos los elementos que la tienen. TorBox responde 409 si ya existe ese nombre.
    func renameTag(id: Int, to name: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["id": id, "new_name": name])
        let req = try makeRequest("tags/edittag", method: "PUT", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Borra la etiqueta y la quita de todos los elementos (los elementos no se borran).
    func deleteTag(id: Int) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["id": id, "operation": "delete"])
        let req = try makeRequest("tags/controltag", method: "POST", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Torrents y descargas web con una etiqueta, en una sola consulta liviana (downloads/mylist, TorBox v9.4).
    /// Solo trae tipo e id: el detalle de cada uno se pide con `item(_:id:)`.
    func taggedRefs(_ tag: String) async throws -> [ItemRef] {
        let req = try makeRequest("downloads/mylist", query: [
            URLQueryItem(name: "bypass_cache", value: "true"),
            URLQueryItem(name: "tag", value: tag),
            URLQueryItem(name: "type", value: "torrent"),
            URLQueryItem(name: "type", value: "webdl"),
            URLQueryItem(name: "limit", value: "1000")
        ])
        let data = try await send(req)
        return (try unwrap([DownloadRow].self, from: data) ?? []).compactMap(\.ref)
    }

    // MARK: Asistente de TorBox (rutas assistant/, TorBox v9.4)

    /// Envía un mensaje al asistente. Devuelve el id de la conversación (para el siguiente mensaje) y los
    /// eventos de la respuesta a medida que llegan. Sin `sessionId` empieza una conversación nueva.
    func assistantChat(_ message: String, sessionId: String?) async throws
        -> (sessionId: String?, events: AsyncThrowingStream<AssistantEvent, Error>) {
        var body: [String: Any] = ["message": message]
        if let sessionId, !sessionId.isEmpty { body["session_id"] = sessionId }
        var req = try makeRequest("assistant/chat", method: "POST",
                                  body: try JSONSerialization.data(withJSONObject: body),
                                  contentType: "application/json")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 120   // el asistente puede tardar mientras usa sus herramientas
        let (bytes, resp) = try await session.bytes(for: req)
        let http = resp as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            var data = Data()
            for try await b in bytes { data.append(b); if data.count > 64_000 { break } }
            throw assistantFailure(status: status, data: data, path: "assistant/chat")
        }
        let newId = http?.value(forHTTPHeaderField: "X-Session-ID")
        let isStream = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").contains("event-stream")
        let stream = AsyncThrowingStream<AssistantEvent, Error> { continuation in
            let task = Task {
                do {
                    if isStream {
                        var parser = AssistantEventParser()
                        for try await line in bytes.lines {
                            if let e = parser.feed(line) {
                                continuation.yield(e)
                                if e == .done { break }
                            }
                        }
                    } else {
                        // TorBox respondió texto simple: se entrega entero al terminar.
                        var lines: [String] = []
                        for try await line in bytes.lines { lines.append(line) }
                        let text = lines.joined(separator: "\n")
                        if !text.isEmpty { continuation.yield(.text(text)) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (newId, stream)
    }

    /// Cuánto del uso diario del asistente se ha gastado.
    func assistantUsage() async throws -> AssistantUsage? {
        let data = try await assistantSend(try makeRequest("assistant/usage"), path: "assistant/usage")
        return try unwrap(AssistantUsage.self, from: data)
    }

    /// Conversaciones abiertas, la más reciente primero.
    func assistantConversations() async throws -> [AssistantConversation] {
        let data = try await assistantSend(try makeRequest("assistant/conversations"), path: "assistant/conversations")
        return (try unwrap([AssistantConversation].self, from: data) ?? []).filter { !$0.id.isEmpty }
    }

    /// Una conversación completa, con sus mensajes.
    func assistantConversation(_ id: String) async throws -> AssistantThread? {
        let path = "assistant/conversations/\(Self.pathSafe(id))"
        let data = try await assistantSend(try makeRequest(path), path: "assistant/conversations/…")
        return try unwrap(AssistantThread.self, from: data)
    }

    /// Como `assistantConversation`, pero devuelve nil solo si TorBox respondió que ya no existe (o vino sin
    /// mensajes). Sin red o con otro error, lanza: la conversación puede seguir ahí.
    func assistantConversationIfExists(_ id: String) async throws -> AssistantThread? {
        let (data, resp) = try await assistantData(try makeRequest("assistant/conversations/\(Self.pathSafe(id))"),
                                                   path: "assistant/conversations/…")
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let env = try? decoder.decode(APIEnvelope<JSONValue>.self, from: data)
        if status == 404 || env?.error == "ITEM_NOT_FOUND" { return nil }
        guard (200..<300).contains(status) else {
            throw assistantFailure(status: status, data: data, path: "assistant/conversations/…")
        }
        let thread = try unwrap(AssistantThread.self, from: data)
        return thread?.messages.isEmpty == false ? thread : nil
    }

    /// Borra una conversación. El uso del día no se devuelve.
    func deleteAssistantConversation(_ id: String) async throws {
        let path = "assistant/conversations/\(Self.pathSafe(id))"
        try checkDeleted(await assistantSend(try makeRequest(path, method: "DELETE"), path: "assistant/conversations/…"))
    }

    /// Borra todas las conversaciones.
    func deleteAllAssistantConversations() async throws {
        try checkDeleted(await assistantSend(try makeRequest("assistant/conversations", method: "DELETE"), path: "assistant/conversations"))
    }

    /// Un 200 con `success: false` no es un borrado. Una respuesta aceptada sin cuerpo sí lo es.
    private func checkDeleted(_ data: Data) throws {
        guard let env = try? decoder.decode(APIEnvelope<JSONValue>.self, from: data), env.success == false else { return }
        Diagnostics.log("API assistant delete refused: \(env.error ?? "-") \(env.detail ?? "")")
        throw APIError.api(AssistantErrorText.message(code: env.error, detail: env.detail ?? env.error, status: 200))
    }

    /// El id de conversación solo puede tener letras, números, - y _ (así lo exige TorBox).
    private static func pathSafe(_ id: String) -> String {
        String(id.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }.prefix(64))
    }

    /// Como `send`, pero con mensajes propios para los rechazos del asistente (IA apagada, plan, límite diario).
    private func assistantSend(_ req: URLRequest, path: String) async throws -> Data {
        let (data, resp) = try await assistantData(req, path: path)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw assistantFailure(status: status, data: data, path: path) }
        return data
    }

    private func assistantData(_ req: URLRequest, path: String) async throws -> (Data, URLResponse) {
        do { return try await session.data(for: req) }
        catch {
            if !Self.isCancellation(error) { Diagnostics.logNet("\(req.httpMethod ?? "GET") \(path)", error.localizedDescription) }
            throw error
        }
    }

    private func assistantFailure(status: Int, data: Data, path: String) -> Error {
        let env = try? decoder.decode(APIEnvelope<JSONValue>.self, from: data)
        Diagnostics.log("HTTP \(status) \(path): \(env?.error ?? "-") \(env?.detail ?? "")")
        return APIError.api(AssistantErrorText.message(code: env?.error, detail: env?.detail, status: status))
    }

    /// Descargas en cola de TorBox (type: torrent o webdl).
    func queued(_ kind: ItemKind) async throws -> [QueuedItem] {
        let req = try makeRequest("queued/getqueued", query: [
            URLQueryItem(name: "type", value: kind == .torrent ? "torrent" : "webdl"),
            URLQueryItem(name: "bypass_cache", value: "true")
        ])
        let data = try await send(req)
        return try unwrap([QueuedItem].self, from: data) ?? []
    }

    /// Operaciones sobre la cola: "start" o "delete".
    func controlQueued(id: Int, operation: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["queued_id": id, "operation": operation])
        let req = try makeRequest("queued/controlqueued", method: "POST", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Datos de referido del propio usuario.
    func referralData() async throws -> ReferralInfo {
        let data = try await send(makeRequest("user/referraldata"))
        let json = try unwrap(JSONValue.self, from: data)
        let info = ReferralInfo(json)
        if info.code == nil { Diagnostics.log("REFERRAL no code found in referraldata") }
        return info
    }

    /// PUT edittorrent / editwebdownload con solo el ID y "airlocked". El ítem debe estar listo (en caché).
    func setAirlock(_ kind: ItemKind, id: Int, on: Bool) async throws {
        let body = try JSONSerialization.data(withJSONObject: [kind.controlIDKey: id, "airlocked": on])
        let req = try makeRequest(kind.editPath, method: "PUT", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Pide a TorBox el enlace CDN temporal (no expone la API key a apps externas).
    func downloadLink(_ kind: ItemKind, id: Int, fileID: Int?, zip: Bool = false) async throws -> URL {
        guard let key = apiKey else { throw APIError.noKey }
        var q = [URLQueryItem(name: "token", value: key),
                 URLQueryItem(name: kind.requestIDKey, value: String(id))]
        if zip { q.append(URLQueryItem(name: "zip_link", value: "true")) }
        else if let fileID { q.append(URLQueryItem(name: "file_id", value: String(fileID))) }
        let req = try makeRequest(kind.requestPath, query: q, auth: false)
        let data = try await send(req)
        guard let s = try unwrap(String.self, from: data), let url = URL(string: s) else { throw APIError.invalidLink }
        return url
    }

    // MARK: Web downloads (fotos, videos y archivos desde YouTube, Instagram, X, Mega, etc.)

    /// POST /webdl/createwebdownload (application/x-www-form-urlencoded).
    func addWebDownload(link: String, password: String?, name: String?, onlyIfCached: Bool) async throws -> CreateResult {
        var fields: [(String, String)] = [("link", link)]
        if let password, !password.isEmpty { fields.append(("password", password)) }
        if let name, !name.isEmpty { fields.append(("name", name)) }
        if onlyIfCached { fields.append(("add_only_if_cached", "true")) }
        let req = try makeRequest("webdl/createwebdownload", method: "POST",
                                  body: Self.formURLEncoded(fields),
                                  contentType: "application/x-www-form-urlencoded")
        // El nombre del campo con el id no está documentado: se prueban los habituales.
        return try createResult(from: await send(req), idKeys: ["webdownload_id", "webdl_id", "web_id", "id"])
    }

    /// Lista de sitios compatibles. Con API key trae además el uso diario real.
    func hosters() async throws -> [Hoster] {
        let req = try makeRequest("webdl/hosters", auth: apiKey != nil)
        let data = try await send(req)
        return try unwrap([Hoster].self, from: data) ?? []
    }

    static func formURLEncoded(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let s = fields.map { k, v in
            (k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k) + "=" +
            (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")
        return Data(s.utf8)
    }

    // MARK: Ajustes y avisos de la cuenta

    /// PUT /user/settings/editsettings con cualquier subconjunto de ajustes.
    func editSettings(_ settings: [String: Any]) async throws {
        let body = try JSONSerialization.data(withJSONObject: settings)
        let req = try makeRequest("user/settings/editsettings", method: "PUT", body: body, contentType: "application/json")
        let data = try await send(req)
        _ = try unwrap(JSONValue.self, from: data)
    }

    /// Los ajustes de la cuenta tal como los manda TorBox. Si no vienen, lanza: mostrar valores por defecto
    /// como si fueran los de la persona sería falso.
    func accountSettings() async throws -> JSONValue {
        let data = try await send(makeRequest("user/me", query: [URLQueryItem(name: "settings", value: "true")]))
        guard let settings = try unwrap(JSONValue.self, from: data)?["settings"], case .object = settings else {
            Diagnostics.log("API user/me: no settings in the answer")
            throw APIError.decoding("sin ajustes")
        }
        return settings
    }

    /// El webhook que la cuenta tiene hoy en TorBox: nil solo si no hay ninguno. Si no se pudo leer, lanza el error.
    func webhookURL() async throws -> String? {
        let url = try await accountSettings()["webhook_url"]?.stringValue ?? ""
        return url.isEmpty ? nil : url
    }

    /// Como `webhookURL`, pero nil también si no se pudo leer.
    func currentWebhookURL() async -> String? {
        (try? await webhookURL()) ?? nil
    }

    // MARK: Servidor (CDN)

    /// GET /speedtest: los servidores de TorBox con un archivo de prueba de cada uno (100 MB el corto, 1 GB el largo).
    /// No necesita API key. TorBox marca como `closest` el más cercano a la IP de quien pregunta.
    func speedtestServers(long: Bool) async throws -> [CDNServer] {
        let req = try makeRequest("speedtest",
                                  query: [URLQueryItem(name: "test_length", value: long ? "long" : "short")],
                                  auth: false)
        let data = try await send(req)
        return try unwrap([CDNServer].self, from: data) ?? []
    }

    /// El servidor que la cuenta tiene elegido (`cdn_selection`: un código como "latm", o "auto").
    func cdnSelection() async throws -> String {
        let value = try await accountSettings()["cdn_selection"]?.stringValue ?? ""
        return value.isEmpty ? CDNServer.autoCode : value.lowercased()
    }

    /// Cambia el servidor de la cuenta. Rige para todo: la web, Stremio y cualquier app.
    func setCDN(_ code: String) async throws {
        try await editSettings(["cdn_selection": code.lowercased()])
    }

    /// POST /notifications/test: TorBox envía un aviso de prueba por los canales activos.
    func sendTestNotification() async throws -> String? {
        let req = try makeRequest("notifications/test", method: "POST")
        let data = try await send(req)
        return try accepted(data, fallback: L("Respuesta inesperada.")).detail
    }

    /// GET /notifications/mynotifications: los avisos de la cuenta, del más nuevo al más antiguo.
    func notices() async throws -> [TorBoxNotice] {
        let req = try makeRequest("notifications/mynotifications",
                                  query: [URLQueryItem(name: "bypass_cache", value: "true")])
        let data = try await send(req)
        let list = try unwrap([TorBoxNotice].self, from: data) ?? []
        return list.sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
    }

    /// POST /notifications/clear/{id}, o /notifications/clear para borrarlos todos.
    func clearNotices(id: Int? = nil) async throws {
        let path = id.map { "notifications/clear/\($0)" } ?? "notifications/clear"
        let data = try await send(makeRequest(path, method: "POST"))
        _ = try unwrap(JSONValue.self, from: data)
    }

    // MARK: Login por código de dispositivo

    func deviceStart(appName: String) async throws -> DeviceStart {
        let req = try makeRequest("user/auth/device/start",
                                  query: [URLQueryItem(name: "app", value: appName)], auth: false)
        let data = try await send(req)
        guard let start = try unwrap(DeviceStart.self, from: data) else { throw APIError.decoding("sin código") }
        return start
    }

    func deviceToken(deviceCode: String) async -> DeviceTokenResult {
        do {
            let body = try JSONSerialization.data(withJSONObject: ["device_code": deviceCode])
            let req = try makeRequest("user/auth/device/token", method: "POST", body: body,
                                      contentType: "application/json", auth: false)
            // Aquí no usamos send(): un 4xx con error DEVICE_CODE_NOT_USED significa "seguir esperando".
            let (data, _) = try await session.data(for: req)
            let env = try decoder.decode(APIEnvelope<JSONValue>.self, from: data)
            switch env.error {
            case "DEVICE_CODE_NOT_USED": return .pending
            case "ITEM_NOT_FOUND": return .expired
            case "DEVICE_CODE_USED": return .alreadyUsed
            default: break
            }
            if env.success == true, let token = Self.extractToken(env.data) { return .token(token) }
            return .failed(env.detail ?? env.error ?? L("Respuesta inesperada."))
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// El formato exacto del token no está documentado: se acepta texto plano o un objeto con claves habituales.
    private static func extractToken(_ v: JSONValue?) -> String? {
        guard let v else { return nil }
        if let s = v.stringValue, !s.isEmpty { return s }
        for k in ["access_token", "token", "api_key", "api_token", "user_token"] {
            if let s = v[k]?.stringValue, !s.isEmpty { return s }
        }
        return nil
    }
}

// MARK: - Reintento de la biblioteca

/// Cuándo volver a pedir la biblioteca después de una falla: a la vuelta siguiente del sondeo y después cada vez
/// más espaciado, hasta una vez por minuto (cada vuelta son 5 s).
struct RefreshRetry: Equatable {
    private(set) var pending = false
    private var wait = 1
    private var left = 0

    init() {}

    mutating func failed() {
        left = wait
        wait = min(wait * 2, 12)
        pending = true
    }

    mutating func succeeded() { self = RefreshRetry() }

    /// Se llama una vez por vuelta: true si en esta toca reintentar.
    mutating func isDue() -> Bool {
        guard pending else { return false }
        left -= 1
        return left <= 0
    }

    /// Un corte pasajero se calla solo si hay algo que mostrar: con la pantalla vacía parecería que no hay nada.
    static func hides(transientOnly: Bool, failures: Int, hasSomethingToShow: Bool) -> Bool {
        transientOnly && failures < 3 && hasSomethingToShow
    }
}

// MARK: - multipart/form-data

struct MultipartForm {
    private let boundary = "TBox-\(UUID().uuidString)"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(_ name: String, _ value: String) {
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(value)\r\n".data(using: .utf8)!)
    }

    mutating func addFile(_ name: String, filename: String, mimeType: String, data: Data) {
        let safe = filename.replacingOccurrences(of: "\"", with: "")
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(safe)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n".data(using: .utf8)!)
    }

    func finalize() -> Data {
        var out = body
        out.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return out
    }
}
