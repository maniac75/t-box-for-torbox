import SwiftUI

/// Cuenta › Servidor y estado de TorBox: el estado del servicio, cuál servidor usa la cuenta, prueba de todos desde
/// el iPhone y recomendaciones.
struct ServerView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var status: ServiceStatusModel
    @StateObject private var tester = ServerTester()
    @State private var confirmCellular = false
    @State private var pending: String?
    /// Servidor tocado en la lista: se ofrece revisarlo solo o usarlo.
    @State private var menuFor: String?
    @State private var applying = false
    @State private var failure: String?

    var body: some View {
        Form {
            StatusSection(model: status)

            Section {
                LabeledContent(L("Servidor de la cuenta")) {
                    if let current = tester.current {
                        HStack(spacing: 6) {
                            if let level = tester.cdnStatus[current] { StatusDot(level: level) }
                            Text(verbatim: CDNServer.displayName(current))
                        }
                    } else if tester.currentFailed {
                        Text("No se pudo leer")
                    } else {
                        ProgressView()
                    }
                }
                if tester.current == nil, tester.currentFailed {
                    Button("Reintentar") { Task { await tester.loadCurrent(state.api) } }
                }
            } footer: {
                Text("Es desde donde TorBox te entrega los archivos. Es de la cuenta: si lo cambias, cambia también para Stremio, la TV y la web.")
            }

            Section {
                if tester.running {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: tester.progress)
                        Text(verbatim: tester.status).font(.footnote).foregroundStyle(.secondary)
                        Label("No salgas de la app hasta que termine: si sales, la prueba se detiene para no guardar datos falsos.",
                              systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    Button("Detener", role: .cancel) { tester.stop() }
                } else {
                    Button {
                        Task {
                            await tester.checkNetwork()
                            if tester.cellular { confirmCellular = true } else { tester.start(state.api) }
                        }
                    } label: {
                        Label(tester.results.isEmpty ? L("Probar servidores") : L("Probar de nuevo"),
                              systemImage: "speedometer")
                    }
                }
                if let notice = tester.interruptedNotice {
                    Label(notice, systemImage: "pause.circle").foregroundStyle(.orange).font(.footnote)
                }
                if case .failed(let message) = tester.phase {
                    Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
                }
                if !tester.running, let when = tester.testedAt {
                    Text(String(format: L(tester.cellular ? "Última prueba: %@, con datos móviles · usó %@" : "Última prueba: %@, en wifi · usó %@"),
                                when.formatted(.relative(presentation: .named)), Fmt.bytes(tester.bytesUsed)))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Mide cada servidor desde este iPhone: con una conexión, como un reproductor, y con varias a la vez, como una descarga. Hazlo en la casa, conectado al mismo internet que la TV. Toma uno o dos minutos y, con internet muy rápido, puede bajar hasta unos 2 GB.")
            }

            if let code = tester.current, code != CDNServer.autoCode, !tester.running {
                Section {
                    if tester.checkingCurrent, tester.checkedCode == code {
                        HStack { ProgressView(); Text("Revisando… No salgas de la app.").foregroundStyle(.secondary) }
                    } else {
                        Button {
                            tester.checkCurrent(state.api)
                        } label: {
                            Label(String(format: L("Revisar solo %@"), code.uppercased()), systemImage: "gauge.with.needle")
                        }
                        .disabled(tester.checkingCurrent)
                    }
                    if let m = tester.currentCheck, tester.checkedCode == code {
                        Text(verbatim: measureLine(m)).font(.footnote).monospacedDigit()
                        Text(String(format: L(tester.currentCheckCellular ? "Con datos móviles · usó %@" : "En wifi · usó %@"),
                                    Fmt.bytes(tester.currentCheckBytes)))
                            .font(.footnote).foregroundStyle(.secondary)
                        if let before = tester.results[code]?.steady, let now = m.steady {
                            Text(String(format: L("En la última prueba: %d Mbps con una conexión."), Int(before)))
                                .font(.footnote).foregroundStyle(now < before * 0.6 ? .orange : .secondary)
                        }
                    }
                } footer: {
                    Text("Unos 15 segundos, solo el servidor de tu cuenta. Útil cuando algo anda lento. Usa hasta unos 250 MB con wifi y unos 60 MB con datos móviles.")
                }
            }

            if tester.phase == .done, !tester.results.isEmpty {
                recommendations
                allServers
            }

            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
            }
        }
        .navigationTitle("Servidor y estado")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            async let a: Void = tester.loadCurrent(state.api)
            async let b: Void = status.refresh()
            _ = await (a, b)
            tester.useStatus(status.page)
        }
        .refreshable {
            async let a: Void = tester.loadCurrent(state.api)
            async let b: Void = status.refresh(force: true)
            _ = await (a, b)
            tester.useStatus(status.page)
        }
        .onDisappear { tester.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { tester.interrupt() }
        }
        .confirmationDialog("Estás con datos móviles", isPresented: $confirmCellular, titleVisibility: .visible) {
            Button("Probar con la versión corta") { tester.start(state.api) }
        } message: {
            Text("Con datos móviles la prueba es más corta y usa hasta unos 250 MB. Para elegir el servidor de la casa, mejor pruébalo con el wifi de la casa.")
        }
        .confirmationDialog(pendingTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            if let code = pending {
                Button(String(format: L("Usar %@"), CDNServer.displayName(code))) { Task { await apply(code) } }
            }
        } message: {
            Text("Cambia el servidor de toda tu cuenta de TorBox: también Stremio, la TV y la web. Rige de inmediato.")
        }
        .confirmationDialog(menuFor.map(CDNServer.displayName) ?? "",
                            isPresented: Binding(get: { menuFor != nil }, set: { if !$0 { menuFor = nil } }),
                            titleVisibility: .visible) {
            if let code = menuFor {
                Button(String(format: L("Revisar solo %@"), code.uppercased())) {
                    tester.checkCurrent(state.api, code: code)
                }
                .disabled(tester.checkingCurrent)
                Button(String(format: L("Usar %@"), CDNServer.displayName(code))) {
                    pending = code
                }
            }
        } message: {
            Text("Revisar solo toma unos 15 segundos y no cambia nada. Usar cambia el servidor de toda la cuenta.")
        }
    }

    private var pendingTitle: String {
        pending.map { String(format: L("¿Usar %@?"), CDNServer.displayName($0)) } ?? ""
    }

    // MARK: Recomendaciones

    @ViewBuilder private var recommendations: some View {
        let watch = tester.forWatching
        let download = tester.forDownloading
        Section {
            if let watch, watch == download {
                recommendationRow(title: L("Para streaming y descargar"), subtitle: L("Stremio, Infuse, VLC y descargas al iPhone"),
                                  code: watch, detail: watchDetail(watch))
            } else {
                if let watch {
                    recommendationRow(title: L("Para streaming"), subtitle: L("Stremio, Infuse, VLC"), code: watch, detail: watchDetail(watch))
                }
                if let download {
                    recommendationRow(title: L("Para descargar"), subtitle: L("Descargas al iPhone"), code: download, detail: downloadDetail(download))
                }
            }
        } header: {
            Text("Recomendación")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if tester.basisCount > 1 {
                    Text(String(format: L("Recomendado con el peor resultado de tus últimas %d pruebas en este lugar, para no cambiarte por un buen momento."),
                                tester.basisCount))
                }
                if let watch, (tester.basis[watch]?.steady ?? 0) < ServerChoice.watchFloor {
                    Text(String(format: L("Ningún servidor llegó a %d Mbps estables con una conexión: un 4K pesado podría cortarse."),
                                Int(ServerChoice.watchFloor)))
                }
                if ServerChoice.connectionIsTheLimit(tester.basis) {
                    Text("Los mejores servidores dan casi lo mismo: el límite es la conexión de este iPhone, no TorBox. Para streaming se eligió el de menor latencia.")
                }
                if tester.cdnStatus.values.contains(where: { $0 == .downtime || $0 == .maintenance }) {
                    Text("Los servidores caídos o en mantención según la página de estado de TorBox no se recomiendan.")
                }
                Text("TorBox usa un solo servidor por cuenta. Si ves más de lo que descargas, quédate con el de streaming. De viaje, prueba de nuevo: el mejor cambia según dónde estés.")
            }
        }
    }

    private func recommendationRow(title: String, subtitle: String, code: String, detail: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: title).font(.subheadline.weight(.semibold))
                Text(verbatim: subtitle).font(.caption2).foregroundStyle(.secondary)
                Text(verbatim: CDNServer.displayName(code)).font(.headline)
                Text(verbatim: detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if tester.current == code {
                Text("En uso").font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
            } else {
                Button("Usar este") { pending = code }
                    .buttonStyle(.borderedProminent)
                    .disabled(applying)
            }
        }
    }

    private func watchDetail(_ code: String) -> String {
        let m = tester.basis[code]
        return [m?.steady.map { String(format: L("%d Mbps estables"), Int($0)) },
                m?.latency.map { String(format: L("%d ms"), Int($0)) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func downloadDetail(_ code: String) -> String {
        let m = tester.basis[code]
        return [m?.multi.map { String(format: L("%d Mbps con varias conexiones"), Int($0)) },
                m?.latency.map { String(format: L("%d ms"), Int($0)) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Todos

    private var allServers: some View {
        Section {
            ForEach(sortedServers) { server in
                Button { menuFor = server.region } label: { serverRow(server) }
                    .foregroundStyle(.primary)
                    .disabled(applying || tester.current == server.region)
            }
            Button { pending = CDNServer.autoCode } label: {
                HStack {
                    Text(verbatim: CDNServer.displayName(CDNServer.autoCode))
                    Spacer()
                    if tester.current == CDNServer.autoCode { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
                }
            }
            .foregroundStyle(.primary)
            .disabled(applying || tester.current == CDNServer.autoCode)
        } header: {
            Text("Todos los servidores")
        } footer: {
            Text("Una conexión: lo que importa para streaming. Varias: lo que importa para descargar (solo en los que se midieron a fondo). El punto de color es el estado según TorBox. Toca uno para revisarlo solo o usarlo.")
        }
    }

    private var sortedServers: [CDNServer] {
        tester.servers.sorted {
            (tester.results[$0.region]?.steady ?? -1) > (tester.results[$1.region]?.steady ?? -1)
        }
    }

    private func serverRow(_ server: CDNServer) -> some View {
        let m = tester.results[server.region]
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let level = tester.cdnStatus[server.region] { StatusDot(level: level) }
                    Text(verbatim: server.displayName)
                    if server.closest {
                        Text("Más cercano").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15), in: Capsule())
                    }
                }
                Text(verbatim: measureLine(m)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if tester.checkedCode == server.region, tester.current != server.region {
                    if tester.checkingCurrent {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text("Revisando… No salgas de la app.")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    } else if let now = tester.currentCheck {
                        Text(String(format: L("Ahora: %@"), measureLine(now)))
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle((now.steady ?? 0) < (m?.steady ?? 0) * 0.6 ? Color.orange : Color.primary)
                        Text(String(format: L(tester.currentCheckCellular ? "Con datos móviles · usó %@" : "En wifi · usó %@"),
                                    Fmt.bytes(tester.currentCheckBytes)))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if tester.current == server.region { Image(systemName: "checkmark").foregroundStyle(Brand.accent) }
        }
    }

    private func measureLine(_ m: ServerMeasure?) -> String {
        guard let m else { return L("Sin medir") }
        var parts: [String] = []
        if let s = m.steady, s >= 1 { parts.append(String(format: L("1 conexión (streaming): %d Mbps"), Int(s))) } else { parts.append(L("No respondió")) }
        if let multi = m.multi { parts.append(String(format: L("varias (descarga): %d Mbps"), Int(multi))) }
        if let l = m.latency { parts.append(String(format: L("%d ms"), Int(l))) }
        return parts.joined(separator: " · ")
    }

    private func apply(_ code: String) async {
        applying = true
        defer { applying = false; pending = nil }
        do {
            try await tester.apply(code, api: state.api)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// Aviso en Cuenta cuando parece que estás de viaje, o cuando volviste y quedó otro servidor.
struct TravelHintCard: View {
    @EnvironmentObject private var state: AppState
    @Binding var hint: TravelHint
    let onTest: () -> Void
    @State private var working = false
    @State private var failure: String?

    init(hint: Binding<TravelHint>, onTest: @escaping () -> Void) {
        _hint = hint
        self.onTest = onTest
    }

    var body: some View {
        switch hint {
        case .none:
            EmptyView()
        case .away(let near):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("¿Estás de viaje?", systemImage: "airplane").font(.headline)
                    Text(String(format: L("TorBox te ubica cerca de %@, no donde hiciste la prueba. Otro servidor podría andar mejor aquí."),
                                CDNServer.displayName(near)))
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Button("Probar servidores") {
                            hint = .none
                            onTest()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Ahora no") {
                            ServerPrefs.dismissedNear = near
                            hint = .none
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        case .back(let home):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Volviste", systemImage: "house").font(.headline)
                    Text(String(format: L("Cambiaste de servidor estando de viaje. ¿Vuelves a %@, el que usabas en casa?"),
                                CDNServer.displayName(home)))
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Button(String(format: L("Volver a %@"), home.uppercased())) {
                            Task {
                                working = true
                                failure = nil
                                do {
                                    try await ServerTester.goHome(home, api: state.api)
                                    hint = .none
                                } catch {
                                    failure = error.localizedDescription
                                }
                                working = false
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(working)
                        Button("Ahora no") {
                            ServerPrefs.changedAway = false
                            hint = .none
                        }
                        .buttonStyle(.bordered)
                    }
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}
