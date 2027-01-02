import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// Extensión de Compartir: aparece como "T-Box" en el menú Compartir de cualquier app.
/// Si puede leer la API key del llavero compartido, envía los enlaces a TorBox ahí mismo.
/// Si no, abre T-Box con los enlaces ya pegados.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        model.close = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        model.openApp = { [weak self] url in await self?.openInContainingApp(url) ?? false }
        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        Task { await model.load(from: extensionContext?.inputItems as? [NSExtensionItem] ?? []) }
    }

    /// Las extensiones no pueden abrir URLs directamente; se busca la aplicación en la cadena
    /// de respondedores y se llama a open(_:options:completionHandler:) por el runtime de Objective-C.
    /// Devuelve false solo si iOS dice que no la abrió. Si no contesta en 3 s se da por abierta:
    /// la falta de respuesta no es un fallo, y avisarlo haría enviar dos veces.
    private func openInContainingApp(_ url: URL) async -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.isKind(of: NSClassFromString("UIApplication") ?? UIResponder.self), r.responds(to: selector),
               let imp = r.method(for: selector) {
                typealias OpenFn = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, (@convention(block) (Bool) -> Void)?) -> Void
                let fn = unsafeBitCast(imp, to: OpenFn.self)
                return await withCheckedContinuation { done in
                    var answered = false
                    let finish: (Bool) -> Void = { opened in
                        guard !answered else { return }
                        answered = true
                        done.resume(returning: opened)
                    }
                    fn(r, selector, url as NSURL, NSDictionary()) { opened in
                        if !opened { Diagnostics.log("SHARE iOS did not open the app") }
                        DispatchQueue.main.async { finish(opened) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        if !answered { Diagnostics.log("SHARE open app: sin respuesta") }
                        finish(true)
                    }
                }
            }
            responder = r.next
        }
        return false
    }
}

@MainActor
final class ShareModel: ObservableObject {
    enum Phase { case loading, ready, sending, done }

    struct Row: Identifiable {
        let id = UUID()
        let link: ParsedLink?
        /// Un archivo .torrent compartido (cuando no es un enlace).
        var file: (name: String, data: Data)?
        var status: String?
        var ok: Bool?

        var title: String { file?.name ?? link?.displayName ?? "" }
        var isTorrent: Bool { file != nil || link?.isTorrent == true }
    }

    /// Algo de lo compartido que no se pudo leer: se muestra en vez de omitirlo.
    struct Unread: Identifiable {
        let id = UUID()
        let name: String
        let reason: String
    }

    enum Loaded {
        case file(name: String, data: Data)
        case notTorrent
        case unreadable(Unread)
    }

    static let torrentType = "org.bittorrent.torrent"
    /// Tope para mandar los archivos a la app dentro del enlace; sobre eso se envían desde aquí.
    static let maxInURL = 700_000

    @Published var phase: Phase = .loading
    @Published var rows: [Row] = []
    @Published var unread: [Unread] = []
    /// Se le pidió a iOS abrir T-Box y todavía no contesta.
    @Published var opening = false
    @Published var hasKey = false
    @Published var message: String?

    var close: () -> Void = {}
    var openApp: (URL) async -> Bool = { _ in false }
    private var api: TorBoxAPI?

    func load(from items: [NSExtensionItem]) async {
        var collected: [String] = []
        var files: [Row] = []
        for item in items {
            if let text = item.attributedContentText?.string { collected.append(text) }
            for provider in item.attachments ?? [] {
                switch await Self.torrentFile(from: provider) {
                case .file(let name, let data):
                    files.append(Row(link: nil, file: (name, data)))
                    continue
                case .unreadable(let what):
                    unread.append(what)
                    continue
                case .notTorrent:
                    break
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    continue   // otro tipo de archivo: no es para TorBox
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                    collected.append(url.absoluteString)
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    collected.append(text)
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                            || (provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
                                && (item.attributedContentText?.string ?? "").isEmpty) {
                    // Si el texto ya venía en el propio elemento, no falta nada.
                    Diagnostics.log("SHARE attachment not readable: \(provider.registeredTypeIdentifiers.joined(separator: ", "))")
                    unread.append(Unread(name: provider.suggestedName ?? L("Enlace o texto"),
                                         reason: L("No se pudo leer. Cópialo y pégalo en T-Box con +.")))
                }
            }
        }
        rows = files + LinkParser.parse(collected.joined(separator: "\n")).links.map { Row(link: $0) }
        if let key = SharedKeychain.load(), !key.isEmpty {
            api = TorBoxAPI(apiKey: key)
            hasKey = true
        }
        // Como compartir en WhatsApp: se abre T-Box con la hoja Agregar y el envío se confirma ahí.
        // Esta pantalla solo queda visible si no se pudo abrir la app.
        // Con algo sin leer no se abre sola: se vería una lista incompleta sin explicación.
        if !rows.isEmpty, unread.isEmpty, await openInTBox() { return }
        phase = .ready
    }

    /// El .torrent de un elemento compartido, ya leído (la extensión recibe una copia).
    static func torrentFile(from provider: NSItemProvider) async -> Loaded {
        let isOurs = provider.hasItemConformingToTypeIdentifier(torrentType)
        guard isOurs || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { return .notTorrent }
        let type = isOurs ? torrentType : UTType.data.identifier
        // El sistema entrega una copia temporal que solo vive dentro de este bloque: se lee ahí mismo.
        let suggested = provider.suggestedName ?? L("Archivo .torrent")
        let loaded: Loaded = await withCheckedContinuation { done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                if let error { Diagnostics.log("FILE share-ext: \(error.localizedDescription)") }
                guard let url else {
                    return done.resume(returning: .unreadable(Unread(name: suggested, reason: L("No se pudo leer ese archivo."))))
                }
                guard isOurs || url.pathExtension.lowercased() == "torrent" else { return done.resume(returning: .notTorrent) }
                do {
                    done.resume(returning: .file(name: url.lastPathComponent, data: try Data(contentsOf: url)))
                } catch {
                    Diagnostics.log("FILE share-ext: \(error.localizedDescription)")
                    done.resume(returning: .unreadable(Unread(name: url.lastPathComponent, reason: L("No se pudo leer ese archivo."))))
                }
            }
        }
        guard case .file(let name, let data) = loaded else { return loaded }
        let base = name.isEmpty ? (provider.suggestedName ?? "file") : name
        guard data.first == UInt8(ascii: "d") else {
            return .unreadable(Unread(name: base, reason: L("No se pudo leer este torrent")))
        }
        guard data.count < 20 * 1024 * 1024 else {
            return .unreadable(Unread(name: base, reason: L("El archivo .torrent pesa más de 20 MB y no se puede enviar.")))
        }
        return .file(name: base.lowercased().hasSuffix(".torrent") ? base : base + ".torrent", data: data)
    }

    func send(onlyIfCached: Bool) async {
        guard let api else { return }
        phase = .sending
        message = nil
        for i in rows.indices {
            do {
                let r: CreateResult
                if let file = rows[i].file {
                    r = try await api.addTorrentFile(file.data, filename: file.name, onlyIfCached: onlyIfCached)
                } else if let link = rows[i].link, link.kind == .magnet {
                    r = try await api.addMagnet(link.value, onlyIfCached: onlyIfCached)
                } else if let link = rows[i].link, link.kind == .torrentURL {
                    r = try await api.addTorrentURL(link.value, onlyIfCached: onlyIfCached)
                } else {
                    r = try await api.addWebDownload(link: rows[i].link?.value ?? "", password: nil, name: nil,
                                                     onlyIfCached: onlyIfCached)
                }
                rows[i].ok = true
                rows[i].status = r.async ? L("Enviado. Aparecerá en la lista en unos segundos.")
                    : r.queuedID != nil && r.itemID == nil
                    ? L("En cola de TorBox: no hay cupos libres ahora") : (r.message ?? L("Agregado"))
            } catch {
                rows[i].ok = false
                rows[i].status = error.localizedDescription
            }
        }
        phase = .done
    }

    /// Los archivos caben en el enlace que abre la app.
    var filesFit: Bool { rows.reduce(0) { $0 + ($1.file?.data.count ?? 0) } <= Self.maxInURL }
    /// Hay algo que pasarle a la app: con archivos muy grandes solo pasan los enlaces, y eso si aquí no se pueden enviar.
    var canOpen: Bool { filesFit || (!hasKey && rows.contains { $0.link != nil }) }

    /// Abre T-Box con lo compartido y cierra esta pantalla solo si se abrió. `tapped`: lo pidió la persona con el botón.
    @discardableResult
    func openInTBox(tapped: Bool = false) async -> Bool {
        guard !opening else { return false }
        opening = true
        defer { opening = false }
        let text = rows.compactMap(\.link?.original).joined(separator: "\n")
        let files = rows.compactMap(\.file)
        var comps = URLComponents()
        comps.scheme = "tbox"
        comps.host = "add"
        var query: [URLQueryItem] = text.isEmpty ? [] : [URLQueryItem(name: "text", value: text)]
        // Los archivos viajan dentro del enlace (no hay carpeta compartida entre la extensión y la app).
        let fits = filesFit
        if !fits, !tapped || !canOpen {
            message = hasKey
                ? L("El archivo es muy grande para pasarlo a T-Box. Envíalo desde aquí con «Enviar a TorBox».")
                : L("El archivo es muy grande para pasarlo a T-Box desde aquí. Guárdalo en la app Archivos y elígelo en T-Box con + › Archivo .torrent.")
            return false
        }
        if fits {
            for file in files {
                query.append(URLQueryItem(name: "name", value: file.name))
                query.append(URLQueryItem(name: "torrent", value: Self.encode(file.data)))
            }
        }
        comps.queryItems = query
        if let url = comps.url, await openApp(url) {
            close()
            return true
        }
        if files.isEmpty || !fits {
            UIPasteboard.general.string = text
            message = L("No se pudo abrir T-Box. Copié el enlace: abre T-Box y toca +.")
        } else if hasKey {
            message = L("No se pudo abrir T-Box con el archivo. Envíalo desde aquí o elígelo en T-Box con + › Archivo .torrent.")
        } else {
            message = L("No se pudo abrir T-Box con el archivo. Guárdalo en la app Archivos y elígelo en T-Box con + › Archivo .torrent.")
        }
        return false
    }

    static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

struct ShareView: View {
    /// El verde de la marca (el mismo acento de la app).
    static let accent = Color(red: 0.165, green: 0.659, blue: 0.400)
    @ObservedObject var model: ShareModel
    @State private var onlyCached = false

    var body: some View {
        NavigationStack {
            List {
                if model.phase == .loading {
                    ProgressView()
                } else if model.rows.isEmpty && model.unread.isEmpty {
                    Text("No encontré un magnet, un enlace ni un archivo .torrent para TorBox en lo que compartiste.")
                        .foregroundStyle(.secondary)
                } else if !model.rows.isEmpty {
                    Section {
                        ForEach(model.rows) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Image(systemName: row.file != nil ? "doc.fill" : row.isTorrent ? "link.badge.plus" : "globe")
                                        .foregroundStyle(ShareView.accent)
                                    Text(row.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Spacer()
                                    if let ok = row.ok {
                                        Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                            .foregroundStyle(ok ? .green : .red)
                                    }
                                }
                                if let s = row.status {
                                    Text(s).font(.caption).foregroundStyle(row.ok == false ? .red : .secondary)
                                }
                            }
                        }
                    } header: {
                        Text(L("Para TorBox"))
                    }
                    if model.hasKey && model.phase == .ready {
                        Toggle("Solo si ya está en caché", isOn: $onlyCached)
                    }
                    if !model.hasKey && model.canOpen {
                        Section {
                            Text("Para enviar directo desde aquí, abre T-Box una vez con tu sesión iniciada. Si tu firma no lo permite, este botón abre T-Box con el enlace.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if !model.unread.isEmpty {
                    Section {
                        ForEach(model.unread) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(verbatim: item.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                                    Spacer()
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                                }
                                Text(verbatim: item.reason).font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                }
                if let m = model.message {
                    Text(m).font(.footnote).foregroundStyle(.orange)
                }
            }
            .navigationTitle("T-Box")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.phase == .done ? L("Listo") : L("Cancelar")) { model.close() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !model.rows.isEmpty && model.phase != .loading {
                    VStack(spacing: 8) {
                        if model.hasKey && model.phase != .done {
                            Button {
                                Task { await model.send(onlyIfCached: onlyCached) }
                            } label: {
                                HStack {
                                    if model.phase == .sending { ProgressView().tint(.black) }
                                    Text(model.phase == .sending ? L("Enviando…") : L("Enviar a TorBox")).font(.headline)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.phase == .sending)
                        }
                        if model.canOpen {
                            Button {
                                Task { await model.openInTBox(tapped: true) }
                            } label: {
                                Text("Abrir en T-Box").frame(maxWidth: .infinity).padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                            .disabled(model.opening)
                        }
                    }
                    .controlSize(.large)
                    .padding()
                    .background(.bar)
                }
            }
        }
        .tint(ShareView.accent)
    }
}
