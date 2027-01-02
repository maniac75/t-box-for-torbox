import SwiftUI

/// Biblioteca única: torrents y descargas web juntos, con filtros, orden y selección múltiple.
struct LibraryView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all = "Todo", torrent = "Torrents", web = "Web"
        var id: String { rawValue }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Todos", active = "En curso", ready = "Listos", favorites = "Favoritos", expired = "Vencidos"
        case seedingEnds = "Siembra termina en 24 h"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .all: return "tray.full"
            case .active: return "arrow.down.circle"
            case .ready: return "checkmark.circle"
            case .favorites: return "star"
            case .expired: return "clock.badge.xmark"
            case .seedingEnds: return "hourglass"
            }
        }
    }

    enum Sort: String, CaseIterable, Identifiable {
        // Los valores son los que quedan guardados en ajustes: "Tamaño" es el orden de mayor a menor.
        case newest = "Más nuevos", oldest = "Más antiguos", name = "Nombre", size = "Tamaño", smallest = "Más pequeños"
        var id: String { rawValue }
        var label: String { self == .size ? "Más grandes" : rawValue }
    }

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var downloads: DownloadManager

    @AppStorage("library.scope") private var scope: Scope = .all
    @AppStorage("library.filter") private var filter: Filter = .all
    @AppStorage("library.sort") private var sort: Sort = .newest

    @State private var search = ""
    /// Etiqueta de TorBox por la que se filtra ("" = todas).
    @State private var tagFilter = ""
    /// Tipo de contenido por el que se filtra: el valor de `ContentType` ("" = todos).
    /// Se recuerda entre aperturas, igual que el filtro "Mostrar".
    @AppStorage("library.type") private var typeFilter = ""
    /// Difumina los nombres de la lista, para mostrar la pantalla o sacar capturas.
    @AppStorage("library.hideNames") private var hideNames = false
    @State private var startingQueue = false
    @ObservedObject private var cast = CastManager.shared
    @State private var showCast = false
    @State private var demoPlaying: IdentifiedURL?
    @State private var toDelete: Torrent?
    @State private var toReport: Torrent?
    @State private var selecting = false
    @State private var selection = Set<ItemRef>()
    @State private var confirmBulkDelete = false
    @State private var working = false
    @State private var notice: String?
    @State private var failure: ActionFailure?
    /// En iPad: el elemento abierto en la columna derecha.
    @State private var opened: ItemRef?
    @State private var path = NavigationPath()
    @State private var columns: NavigationSplitViewVisibility = .all

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    // MARK: Datos

    private var source: [Torrent] {
        switch scope {
        case .all: return state.torrents + state.webDownloads
        case .torrent: return state.torrents
        case .web: return state.webDownloads
        }
    }

    private var hasExpired: Bool { (state.torrents + state.webDownloads).contains(where: \.isExpired) }
    private var hasSeedingEnd: Bool { state.torrents.contains { $0.seedingEndsSoon() } }

    private func passesFilter(_ t: Torrent) -> Bool {
        if !tagFilter.isEmpty && !t.tags.contains(tagFilter) { return false }
        if !typeFilter.isEmpty && t.contentType.rawValue != typeFilter { return false }
        switch filter {
        case .all: return true
        case .active: return !t.isReady && !t.isExpired
        case .ready: return t.isReady
        case .favorites: return state.isFavorite(t)
        case .expired: return t.isExpired
        case .seedingEnds: return t.seedingEndsSoon()
        }
    }


    private func sorted(_ list: [Torrent]) -> [Torrent] {
        switch sort {
        case .newest: return list.sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
        case .oldest: return list.sorted { ($0.createdDate ?? .distantFuture) < ($1.createdDate ?? .distantFuture) }
        case .name: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size: return list.sorted { $0.size > $1.size }
        case .smallest: return list.sorted { $0.size < $1.size }
        }
    }

    private var visible: [Torrent] {
        // Favoritos arriba, respetando el orden elegido dentro de cada grupo.
        let all = sorted(source.filter { passesFilter($0) && $0.matches(search) })
        return all.filter { state.isFavorite($0) } + all.filter { !state.isFavorite($0) }
    }

    private struct QueueEntry: Identifiable {
        let kind: ItemKind
        let item: QueuedItem
        var id: String { "\(kind.rawValue)-\(item.id)" }
    }

    private var queue: [QueueEntry] {
        let t = scope == .web ? [] : state.queuedTorrents.map { QueueEntry(kind: .torrent, item: $0) }
        let w = scope == .torrent ? [] : state.queuedWeb.map { QueueEntry(kind: .web, item: $0) }
        return t + w
    }

    private var selectedItems: [Torrent] { visible.filter { selection.contains($0.ref) } }
    private var selectedReady: [Torrent] { selectedItems.filter(\.isReady) }
    private var canAirlock: Bool { state.user?.isFree != true }

    private var title: String {
        if selecting {
            return selection.isEmpty ? L("Seleccionar") : String(format: L("%d seleccionados"), selection.count)
        }
        return L("Biblioteca")
    }

    /// Abre la descarga que otra parte de la app pidió mostrar (`state.pendingOpen`).
    private func openPending() {
        guard let ref = state.pendingOpen else { return }
        state.pendingOpen = nil
        if isPad {
            opened = ref
        } else {
            path = NavigationPath([ref])
        }
    }

    // MARK: Vista

    /// En iPhone, una pila: la lista y, al tocar, el detalle encima. En iPad, dos columnas: la lista a la
    /// izquierda y el elemento abierto a la derecha.
    var body: some View {
        if isPad {
            NavigationSplitView(columnVisibility: $columns) {
                listContent
            } detail: {
                if let ref = opened, state.item(ref) != nil {
                    NavigationStack { TorrentDetailView(ref: ref) }.id(ref)
                } else {
                    ContentUnavailableView("Elige algo de tu biblioteca", systemImage: "books.vertical",
                                           description: Text("Aquí verás sus archivos y lo que puedes hacer con ellos."))
                }
            }
            .navigationSplitViewStyle(.balanced)
            .onAppear { openPending() }
            .onChange(of: state.pendingOpen) { _, _ in openPending() }
        } else {
            NavigationStack(path: $path) { listContent }
                .onAppear { openPending() }
                .onChange(of: state.pendingOpen) { _, _ in openPending() }
        }
    }

    private var listContent: some View {
            List(selection: selecting ? $selection : nil) {
                if !selecting {
                    Picker("Tipo", selection: $scope) {
                        ForEach(Scope.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                    if filter != .all {
                        Button { filter = .all } label: {
                            Label(String(format: L("Mostrando: %@ · Ver todos"), L(filter.rawValue)),
                                  systemImage: "line.3.horizontal.decrease.circle.fill")
                                .font(.footnote)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                    }

                    if !typeFilter.isEmpty {
                        Button { typeFilter = "" } label: {
                            Label(String(format: L("Tipo: %@ · Ver todos"), L(typeFilter)),
                                  systemImage: ContentType(rawValue: typeFilter)?.icon ?? "square.grid.2x2")
                                .font(.footnote)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                    }

                    if !tagFilter.isEmpty {
                        Button { tagFilter = "" } label: {
                            Label(String(format: L("Etiqueta: %@ · Ver todas"), tagFilter), systemImage: "tag.fill")
                                .font(.footnote)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                    }
                }

                if let err = state.errorMessage {
                    Label(err, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.footnote)
                    if let hint = state.serviceHint {
                        Label(String(format: L("No es tu internet: la página de estado de TorBox dice «%@»."), hint),
                              systemImage: "antenna.radiowaves.left.and.right.slash")
                            .foregroundStyle(.secondary).font(.footnote)
                    }
                }

                if !queue.isEmpty && !selecting && filter != .ready && filter != .favorites && filter != .expired {
                    queueSection
                }

                ForEach(visible, id: \.ref) { t in
                    row(t)
                }
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, .constant(selecting ? .active : .inactive))
            .overlay { emptyState }
            .overlay {
                if !state.didLoadOnce && source.isEmpty && queue.isEmpty {
                    LibraryLoadingView()
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.35), value: state.didLoadOnce)
            .overlay(alignment: .top) {
                if let notice {
                    Text(notice)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.top, 6)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting { bulkBar } else { ActivityBar() }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(selecting ? .inline : .large)
            .navigationDestination(for: ItemRef.self) { ref in TorrentDetailView(ref: ref) }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar por nombre, archivo o etiqueta")
            .refreshable { await state.refresh() }
            .toolbar { toolbar }
            .sheet(isPresented: $showCast) { CastView() }
            .fullScreenCover(item: $demoPlaying) { PlayerHost(item: $0) }
            .sheet(item: $toReport) { t in
                ReportSheet(item: t) { flash(L("Reporte enviado a TorBox")) }
            }
            .confirmationDialog("¿Eliminar de TorBox?",
                                isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible,
                                presenting: toDelete) { t in
                Button("Eliminar", role: .destructive) {
                    Task {
                        if let reason = await state.delete(t) {
                            failure = await .afterDialog(L("No se pudo eliminar"), reason)
                        }
                    }
                }
            } message: { t in
                if !hideNames { Text(t.name) }
            }
            .confirmationDialog(String(format: L("¿Eliminar %d de TorBox?"), selection.count),
                                isPresented: $confirmBulkDelete,
                                titleVisibility: .visible) {
                Button(String(format: L("Eliminar %d"), selection.count), role: .destructive) {
                    let items = selectedItems
                    Task {
                        working = true
                        let failed = await state.deleteMany(items)
                        working = false
                        endSelection()
                        flash(failed == 0 ? String(format: L("%d eliminados"), items.count)
                                          : String(format: L("%d no se pudieron eliminar"), failed))
                    }
                }
            } message: {
                Text("Se borran de tu cuenta de TorBox. Lo que ya bajaste al iPhone no se toca.")
            }
            .failureAlert($failure)
            .onChange(of: visible.map(\.ref)) { _, refs in
                // Si algo seleccionado desaparece (otro filtro, se borró), deja de contar.
                selection.formIntersection(refs)
                // En iPad, si lo abierto ya no existe (se borró), la columna derecha vuelve a quedar vacía.
                if let ref = opened, state.item(ref) == nil { opened = nil }
            }
            .task {
                await state.refresh()
                state.startPolling()
            }
            #if DEBUG
            .onAppear {
                // Modo demostración: la captura de selección múltiple.
                if Demo.isOn, Demo.screen == "mkv", let url = Demo.mkvURL {
                    demoPlaying = IdentifiedURL(url: url, key: "demo-mkv", title: url.lastPathComponent, engine: true)
                }
                if Demo.isOn, Demo.screen == "select" {
                    selecting = true
                    selection = Set(visible.prefix(3).map(\.ref))
                }
            }
            #endif
    }

    @ViewBuilder
    private func row(_ t: Torrent) -> some View {
        let favorite = state.isFavorite(t)
        let content = TorrentRow(torrent: t, favorite: favorite, showKind: scope == .all)
        Group {
            if selecting {
                content
            } else if isPad {
                Button { opened = t.ref } label: { content }
                    .tint(.primary)
                    .listRowBackground(opened == t.ref ? Brand.accent.opacity(0.18) : nil)
            } else {
                NavigationLink(value: t.ref) { content }
            }
        }
        .swipeActions {
            if !selecting {
                // Sin role: .destructive: con ese rol iOS da la fila por eliminada en el acto, y aquí
                // primero se pide confirmación.
                Button { toDelete = t } label: { Label("Eliminar", systemImage: "trash") }
                    .tint(.red)
            }
        }
        .swipeActions(edge: .leading) {
            if !selecting {
                Button { state.toggleFavorite(t) } label: {
                    Label(favorite ? L("Quitar de favoritos") : L("Favorito"),
                          systemImage: favorite ? "star.slash" : "star.fill")
                }
                .tint(.yellow)
                if t.isReady && canAirlock {
                    Button {
                        Task {
                            if let reason = await state.setAirlock(t, on: !t.airlocked) {
                                failure = ActionFailure(title: L("No se pudo cambiar AirLock"), reason: reason)
                            }
                        }
                    } label: {
                        Label(t.airlocked ? L("Quitar AirLock") : L("AirLock"),
                              systemImage: t.airlocked ? "lock.open" : "lock.fill")
                    }
                    .tint(.indigo)
                }
            }
        }
        .contextMenu {
            if !selecting {
                Button { state.toggleFavorite(t) } label: {
                    Label(favorite ? L("Quitar de favoritos") : L("Favorito"),
                          systemImage: favorite ? "star.slash" : "star")
                }
                Button {
                    selection = [t.ref]
                    withAnimation { selecting = true }
                } label: { Label("Seleccionar", systemImage: "checkmark.circle") }
                if TorrentOperation.resume.applies(to: t) {
                    Button { run(.resume, [t]) } label: { Label("Reanudar", systemImage: "play.fill") }
                }
                if TorrentOperation.stopSeeding.applies(to: t) {
                    Button { run(.stopSeeding, [t]) } label: { Label("Dejar de sembrar", systemImage: "stop.circle") }
                }
                Divider()
                Button { toReport = t } label: {
                    Label("Reportar un problema", systemImage: "exclamationmark.bubble")
                }
                Button(role: .destructive) { toDelete = t } label: { Label("Eliminar", systemImage: "trash") }
            }
        }
    }

    private var queueSection: some View {
        Section {
            ForEach(queue) { q in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if scope == .all { KindIcon(kind: q.kind) }
                        Text(q.item.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                            .modifier(HiddenName(hidden: hideNames))
                    }
                    Text("En cola de TorBox: empieza cuando haya un cupo libre.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button {
                        controlQueued(q, "delete", failed: L("No se pudo eliminar"))
                    } label: { Label("Eliminar", systemImage: "trash") }
                    .tint(.red)
                }
                .swipeActions(edge: .leading) {
                    Button {
                        controlQueued(q, "start", failed: L("No se pudo iniciar"))
                    } label: { Label("Iniciar", systemImage: "play.fill") }
                    .tint(Brand.accent)
                }
            }
            if queue.count > 1 {
                Button {
                    Task {
                        startingQueue = true
                        let result = await state.startQueue()
                        startingQueue = false
                        if result.started > 0 {
                            Toaster.shared.show(String(format: L("Iniciadas: %d"), result.started), detail: result.reason)
                        } else if let reason = result.reason {
                            // TorBox no dice con un código que falten cupos: se muestra también lo que contestó.
                            failure = ActionFailure(title: result.refused ? L("No hay cupos libres. Siguen en la cola.")
                                                                          : L("No se pudo iniciar"), reason: reason)
                        }
                    }
                } label: {
                    Label("Iniciar todas", systemImage: "play.fill")
                }
                .disabled(startingQueue)
            }
        } header: {
            Text(String(format: L("En cola (%d)"), queue.count))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let limit = state.user?.slotLimit {
                    Text(String(format: L("Cupos de descarga en uso: %d de %d."), min(state.activeInTorBox.count, limit), limit))
                }
                Text("Desliza a la derecha para intentar iniciarla ahora, o a la izquierda para borrarla.")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if source.isEmpty && queue.isEmpty && !state.libraryConfirmed {
            // TorBox todavía no entregó la biblioteca completa: no se sabe si está vacía. Antes del primer
            // intento se ve la pantalla de carga.
            if state.didLoadOnce {
                ContentUnavailableView {
                    Label("No se pudo cargar", systemImage: "wifi.exclamationmark")
                } description: {
                    // El motivo, si lo hay, ya sale arriba de la lista.
                    if state.errorMessage == nil { Text("Revisa tu conexión e inténtalo de nuevo.") }
                } actions: {
                    Button("Reintentar") { Task { await state.refresh() } }
                        .buttonStyle(.bordered)
                        .disabled(state.isLoading)
                }
            }
        } else if source.isEmpty && queue.isEmpty && !state.isLoading {
            ContentUnavailableView {
                Label {
                    Text("Tu biblioteca está vacía")
                } icon: {
                    BrandCube().frame(width: 72, height: 72)
                }
            } description: {
                Text("Toca + para agregar un magnet, un archivo .torrent o un enlace web.")
            }
        } else if !search.isEmpty && visible.isEmpty {
            ContentUnavailableView.search(text: search)
        } else if visible.isEmpty && queue.isEmpty && !state.isLoading {
            ContentUnavailableView(L("Nada por aquí"),
                                   systemImage: filter.icon,
                                   description: Text("Ningún elemento coincide con este filtro."))
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                let all = Set(visible.map(\.ref))
                Button(selection == all && !all.isEmpty ? L("Ninguno") : L("Todos")) {
                    selection = selection == all ? [] : all
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Listo") { endSelection() }.bold()
            }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                if cast.isActive {
                    Button { showCast = true } label: { Image(systemName: "tv") }
                        .accessibilityLabel(Text("Chromecast"))
                } else if state.isLoading {
                    ProgressView()
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("Mostrar", selection: $filter) {
                        // «Vencidos» y «Siembra termina en 24 h» solo aparecen cuando hay alguno.
                        ForEach(Filter.allCases.filter { ($0 != .expired || filter == .expired || hasExpired)
                            && ($0 != .seedingEnds || filter == .seedingEnds || hasSeedingEnd) }) { f in
                            Label(LocalizedStringKey(f.rawValue), systemImage: f.icon).tag(f)
                        }
                    }
                    Picker("Ordenar", selection: $sort) {
                        ForEach(Sort.allCases) { Text(LocalizedStringKey($0.label)).tag($0) }
                    }
                    Picker(selection: $typeFilter) {
                        Text("Todos los tipos").tag("")
                        ForEach(ContentType.allCases) { type in
                            Label(LocalizedStringKey(type.rawValue), systemImage: type.icon).tag(type.rawValue)
                        }
                    } label: {
                        Label("Tipo de contenido", systemImage: "square.grid.2x2")
                    }
                    .pickerStyle(.menu)
                    if !state.allTags.isEmpty {
                        Picker(selection: $tagFilter) {
                            Text("Todas las etiquetas").tag("")
                            ForEach(state.allTags, id: \.self) { tag in
                                Text(verbatim: tag).tag(tag)
                            }
                        } label: {
                            Label("Etiqueta", systemImage: "tag")
                        }
                        .pickerStyle(.menu)
                    }
                    Divider()
                    Toggle(isOn: $hideNames) {
                        Label("Ocultar nombres", systemImage: "eye.slash")
                    }
                    Button { withAnimation { selecting = true } } label: {
                        Label("Seleccionar", systemImage: "checkmark.circle")
                    }
                    .disabled(visible.isEmpty)
                } label: {
                    Image(systemName: filter == .all && tagFilter.isEmpty
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityLabel(L("Filtrar y ordenar"))
                Button { state.openAdd() } label: { Image(systemName: "plus") }
                    .accessibilityLabel(L("Agregar"))
            }
        }
    }

    // MARK: Acciones en lote

    private var bulkBar: some View {
        let items = selectedItems
        let ready = selectedReady
        let allFavorite = !items.isEmpty && items.allSatisfy { state.isFavorite($0) }
        let allLocked = !ready.isEmpty && ready.allSatisfy(\.airlocked)
        return HStack(spacing: 0) {
            bulkButton(allFavorite ? L("Quitar") : L("Favorito"),
                       icon: allFavorite ? "star.slash" : "star.fill",
                       enabled: !items.isEmpty) {
                state.setFavorite(items, !allFavorite)
                flash(allFavorite ? L("Quitados de favoritos") : L("Marcados como favoritos"))
            }
            if canAirlock {
                bulkButton(allLocked ? L("Quitar AirLock") : L("AirLock"),
                           icon: allLocked ? "lock.open" : "lock.fill",
                           enabled: !ready.isEmpty) {
                    Task {
                        working = true
                        let failed = await state.airlockMany(ready, on: !allLocked)
                        working = false
                        flash(failed == 0 ? (allLocked ? L("AirLock quitado") : L("AirLock activado"))
                                          : String(format: L("%d no se pudieron cambiar"), failed))
                    }
                }
            }
            bulkButton(L("Al iPhone"), icon: "iphone.and.arrow.forward", enabled: !ready.isEmpty) {
                downloadToPhone(ready)
            }
            bulkButton(L("Eliminar"), icon: "trash", enabled: !items.isEmpty, destructive: true) {
                confirmBulkDelete = true
            }
            moreMenu(items)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .overlay { if working { ProgressView().controlSize(.large) } }
        .disabled(working)
    }

    private func bulkButton(_ title: String, icon: String, enabled: Bool, destructive: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(destructive ? Color.red : Color.accentColor)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    /// Lo que no cabe en la barra: invertir la selección y las acciones que TorBox tiene solo para torrents.
    /// Cada acción aparece solo si le sirve a algo de lo marcado, con cuántos.
    private func moreMenu(_ items: [Torrent]) -> some View {
        let stalled = items.filter { TorrentOperation.reannounce.applies(to: $0) }
        let stopped = items.filter { TorrentOperation.resume.applies(to: $0) }
        let seeding = items.filter { TorrentOperation.stopSeeding.applies(to: $0) }
        return Menu {
            Button {
                selection = SelectionRule.inverted(selection, in: visible.map(\.ref))
            } label: { Label("Invertir selección", systemImage: "arrow.left.arrow.right") }
            Section {
                if !stalled.isEmpty {
                    Button { run(.reannounce, stalled) } label: {
                        Label(String(format: L("Buscar más peers (%d)"), stalled.count),
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                if !stopped.isEmpty {
                    Button { run(.resume, stopped) } label: {
                        Label(String(format: L("Reanudar (%d)"), stopped.count), systemImage: "play.fill")
                    }
                }
                if !seeding.isEmpty {
                    Button { run(.stopSeeding, seeding) } label: {
                        Label(String(format: L("Dejar de sembrar (%d)"), seeding.count), systemImage: "stop.circle")
                    }
                }
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "ellipsis.circle").font(.title3)
                Text("Más").font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
        .menuOrder(.fixed)
    }

    /// Le pide a TorBox la acción para cada torrent y dice cómo resultó.
    private func run(_ operation: TorrentOperation, _ items: [Torrent]) {
        Task {
            working = true
            let failed = await state.runMany(operation, on: items)
            working = false
            if failed > 0 {
                flash(String(format: L("%d no se pudieron cambiar"), failed))
                return
            }
            switch operation {
            case .reannounce: flash(L("Buscando más peers"))
            case .resume: flash(String(format: L("Reanudados: %d"), items.count))
            case .stopSeeding: flash(String(format: L("Dejaron de sembrar: %d"), items.count))
            }
        }
    }

    /// Inicia o borra algo de la cola de TorBox y, si no resulta, dice por qué.
    private func controlQueued(_ q: QueueEntry, _ operation: String, failed: String) {
        Task {
            if let reason = await state.controlQueued(q.item, kind: q.kind, operation: operation) {
                failure = ActionFailure(title: failed, reason: reason)
            }
        }
    }

    /// Un archivo se baja tal cual; si tiene varios, como .zip.
    /// El enlace de cada descarga se pide cuando le toca su turno.
    private func downloadToPhone(_ items: [Torrent]) {
        for t in items { downloads.startWhole(t) }
        endSelection()
        flash(String(format: L("%d descargas iniciadas"), items.count))
    }

    private func endSelection() {
        withAnimation {
            selecting = false
            selection.removeAll()
        }
    }

    private func flash(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation { if notice == text { notice = nil } }
        }
    }
}

/// Ícono chico que distingue un torrent de una descarga web en la vista "Todo".
struct KindIcon: View {
    let kind: ItemKind
    var body: some View {
        Image(systemName: kind == .torrent ? "arrow.down.doc" : "link")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityLabel(kind == .torrent ? L("Torrent") : L("Descarga web"))
    }
}
