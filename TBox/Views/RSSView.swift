import SwiftUI

/// Fuentes RSS de TorBox (plan Pro): TorBox las revisa cada cierto tiempo y agrega solo lo que pase los filtros.
struct RSSView: View {
    @EnvironmentObject private var state: AppState
    @State private var feeds: [RSSFeed] = []
    @State private var loaded = false
    @State private var failure: String?
    @State private var editing: RSSFeed?
    @State private var creating = false

    var body: some View {
        List {
            if let failure {
                Section {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } footer: {
                    Text("Las fuentes RSS son del plan Pro de TorBox.")
                }
            }
            if loaded && feeds.isEmpty && failure == nil {
                ContentUnavailableView("Sin fuentes RSS", systemImage: "dot.radiowaves.up.forward",
                                       description: Text("Agrega una fuente con el botón + y TorBox bajará solo lo nuevo que pase tus filtros."))
            }
            ForEach(feeds) { feed in
                NavigationLink { RSSItemsView(feed: feed) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: feed.name)
                        Text(verbatim: [feed.status, feed.statusMessage].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { Task { await control(feed, "delete") } } label: {
                        Label("Eliminar", systemImage: "trash")
                    }
                    Button { editing = feed } label: { Label("Editar", systemImage: "pencil") }
                }
                .swipeActions(edge: .leading) {
                    Button { Task { await control(feed, "update") } } label: {
                        Label("Revisar ahora", systemImage: "arrow.clockwise")
                    }
                    .tint(Brand.accent)
                    Button { Task { await control(feed, feed.isPaused ? "resume" : "pause") } } label: {
                        Label(feed.isPaused ? "Reanudar" : "Pausar", systemImage: feed.isPaused ? "play.fill" : "pause.fill")
                    }
                }
            }
            if !feeds.isEmpty {
                Section {} footer: {
                    Text("Desliza a la derecha para revisar ahora o pausar; a la izquierda para editar o eliminar.")
                }
            }
        }
        .overlay { if !loaded { ProgressView() } }
        .navigationTitle("RSS")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("Agregar"))
            }
        }
        .sheet(isPresented: $creating) { RSSEditView(feed: RSSFeed(), creating: true) { await load() } }
        .sheet(item: $editing) { feed in RSSEditView(feed: feed, creating: false) { await load() } }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        #if DEBUG
        if Demo.isOn { feeds = Demo.rssFeeds; loaded = true; return }
        #endif
        do {
            feeds = try await state.api.rssFeeds()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        loaded = true
    }

    private func control(_ feed: RSSFeed, _ operation: String) async {
        do {
            try await state.api.controlRSS(id: feed.id, operation: operation)
            await load()
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Lo que TorBox encontró en una fuente.
struct RSSItemsView: View {
    let feed: RSSFeed
    @EnvironmentObject private var state: AppState
    @State private var items: [RSSItem] = []
    @State private var loaded = false
    @State private var failure: String?

    var body: some View {
        List {
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            if loaded && items.isEmpty && failure == nil {
                ContentUnavailableView("Nada todavía", systemImage: "tray",
                                       description: Text("TorBox aún no encuentra elementos en esta fuente."))
            }
            ForEach(items) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.downloaded ? "checkmark.circle.fill" : item.ignored ? "minus.circle" : "circle")
                        .foregroundStyle(item.downloaded ? Brand.accent : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.name).font(.subheadline)
                        Text(item.downloaded ? L("Agregado a TorBox") : item.ignored ? L("Descartado por los filtros") : (item.status ?? L("Pendiente")))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .overlay { if !loaded { ProgressView() } }
        .navigationTitle(Text(verbatim: feed.name))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            #if DEBUG
            if Demo.isOn { loaded = true; return }
            #endif
            do { items = try await state.api.rssItems(feedID: feed.id) } catch { failure = error.localizedDescription }
            loaded = true
        }
    }
}

/// Crear o editar una fuente, con un probador de los filtros.
struct RSSEditView: View {
    @State var feed: RSSFeed
    let creating: Bool
    let onSaved: () async -> Void

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var sample = ""
    @State private var known: [RSSItem] = []
    @State private var working = false
    @State private var failure: String?

    private var patternsOK: Bool { RSSFilter.isValid(feed.doRegex) && RSSFilter.isValid(feed.dontRegex) }
    private var canSave: Bool {
        !feed.name.trimmingCharacters(in: .whitespaces).isEmpty && patternsOK
            && (!creating || feed.url.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("http"))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $feed.name)
                    if creating {
                        TextField("https://…/rss", text: $feed.url)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    } else {
                        Text(verbatim: feed.url).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Picker("Tipo", selection: $feed.type) {
                        Text("Torrents").tag("torrent")
                        Text("Usenet").tag("usenet")
                        Text("Descargas web").tag("webdl")
                    }
                } header: {
                    Text("Fuente")
                }

                Section {
                    TextField("Solo lo que calce con…", text: $feed.doRegex)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Nunca lo que calce con…", text: $feed.dontRegex)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if !patternsOK {
                        Label("Uno de los filtros está mal escrito.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                } header: {
                    Text("Filtros")
                } footer: {
                    Text("Son expresiones regulares. Ejemplo: 1080p|2160p en el primero y CAM|TS en el segundo. Vacío = sin filtro.")
                }

                Section {
                    TextField("Pega un nombre para probar", text: $sample)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if !sample.trimmingCharacters(in: .whitespaces).isEmpty {
                        verdictRow(RSSFilter.verdict(name: sample, wanted: feed.doRegex, unwanted: feed.dontRegex))
                    }
                    if !known.isEmpty, patternsOK {
                        let passing = known.filter { RSSFilter.verdict(name: $0.name, wanted: feed.doRegex, unwanted: feed.dontRegex) == .accepted }
                        LabeledContent("De lo que hay hoy en la fuente", value: String(format: L("%d de %d pasan"), passing.count, known.count))
                        ForEach(passing.prefix(5)) { Text(verbatim: $0.name).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                } header: {
                    Text("Probar los filtros")
                } footer: {
                    Text("La prueba se hace en el iPhone y no distingue mayúsculas; TorBox podría evaluar algún caso distinto.")
                }

                Section {
                    Stepper(value: $feed.scanInterval, in: 10...1440, step: 10) {
                        LabeledContent("Revisar cada", value: String(format: L("%d min"), feed.scanInterval))
                    }
                    Stepper(value: $feed.dontOlderThan, in: 0...365) {
                        LabeledContent("Ignorar lo más antiguo que",
                                       value: feed.dontOlderThan == 0 ? L("Sin límite") : String(format: L("%d días"), feed.dontOlderThan))
                    }
                    if feed.type == "torrent" {
                        Picker("Sembrar torrents", selection: $feed.torrentSeeding) {
                            Text("Automático").tag(1)
                            Text("Siempre").tag(2)
                            Text("Nunca").tag(3)
                        }
                    }
                }

                if let failure {
                    Section { Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
            }
            .navigationTitle(creating ? L("Nueva fuente RSS") : L("Editar fuente RSS"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { Task { await save() } }.disabled(!canSave || working)
                }
            }
            .task {
                guard !creating else { return }
                #if DEBUG
                if Demo.isOn { return }
                #endif
                known = (try? await state.api.rssItems(feedID: feed.id)) ?? []
            }
        }
    }

    @ViewBuilder private func verdictRow(_ verdict: RSSFilter.Verdict) -> some View {
        switch verdict {
        case .accepted: Label("Pasaría: TorBox lo agregaría.", systemImage: "checkmark.circle.fill").foregroundStyle(Brand.accent)
        case .notWanted: Label("No pasaría: no calza con el primer filtro.", systemImage: "xmark.circle").foregroundStyle(.secondary)
        case .excluded: Label("No pasaría: calza con el segundo filtro.", systemImage: "xmark.circle").foregroundStyle(.secondary)
        case .badPattern: Label("Uno de los filtros está mal escrito.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }

    private func save() async {
        #if DEBUG
        if Demo.isOn { dismiss(); return }
        #endif
        working = true
        defer { working = false }
        do {
            try await state.api.saveRSS(feed, creating: creating)
            await onSaved()
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
