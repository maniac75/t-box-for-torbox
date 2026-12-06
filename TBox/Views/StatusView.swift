import SwiftUI

/// Carga la página de estado de TorBox y la comparte entre la línea de Cuenta y la pantalla de detalle.
@MainActor
final class ServiceStatusModel: ObservableObject {
    @Published private(set) var page: StatusPage?
    @Published private(set) var loaded = false
    @Published private(set) var checkedAt: Date?
    @Published private(set) var loading = false

    var summary: ServiceSummary {
        loaded ? ServiceSummary.make(page, accountCDN: ServerPrefs.accountCDN) : ServiceSummary(level: .unknown, affected: [])
    }

    /// Pide la página si no se pidió hace poco (o siempre con `force`).
    func refresh(force: Bool = false) async {
        if !force, let checkedAt, Date().timeIntervalSince(checkedAt) < 60 { return }
        guard !loading else { return }
        loading = true
        page = await StatusPage.fetch()
        loaded = true
        checkedAt = Date()
        loading = false
    }
}

extension StatusLevel {
    var color: Color {
        switch self {
        case .operational: return .green
        case .degraded: return .orange
        case .downtime: return .red
        case .maintenance: return .blue
        case .notMonitored, .unknown: return .gray
        }
    }
}

extension ServiceSummary.Level {
    var color: Color {
        switch self {
        case .ok: return .green
        case .degraded: return .orange
        case .down: return .red
        case .maintenance: return .blue
        case .unknown: return .gray
        }
    }
}

struct StatusDot: View {
    let color: Color
    init(level: StatusLevel) { color = level.color }
    init(color: Color) { self.color = color }
    var body: some View {
        Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true)
    }
}

/// La fila de Cuenta que lleva a Servidor y estado de TorBox: el servidor de la cuenta y una frase con el estado.
struct TorBoxRow: View {
    @ObservedObject var model: ServiceStatusModel
    let server: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe.americas").foregroundStyle(Brand.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text("Servidor y estado de TorBox")
                HStack(spacing: 6) {
                    if model.loaded {
                        StatusDot(color: model.summary.level.color)
                    } else {
                        ProgressView().controlSize(.mini)
                    }
                    Text(verbatim: line).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    private var line: String {
        let status = model.loaded ? model.summary.text : L("Revisando el estado de TorBox…")
        guard let server, server != CDNServer.autoCode else { return status }
        return server.uppercased() + " · " + status
    }
}

/// Arriba de Servidor y estado de TorBox: el resumen, los incidentes abiertos que te tocan y la página de estado.
/// Los servidores de otras regiones y el historial no se muestran: están en la página web.
struct StatusSection: View {
    @ObservedObject var model: ServiceStatusModel

    var body: some View {
        Section {
            HStack(spacing: 10) {
                if model.loaded {
                    StatusDot(color: model.summary.level.color)
                } else {
                    ProgressView().controlSize(.small)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.loaded ? model.summary.text : L("Revisando el estado de TorBox…"))
                        .font(.headline)
                    if let at = model.checkedAt {
                        Text(String(format: L("Revisado %@"), at.formatted(date: .omitted, time: .shortened)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let page = model.page {
                ForEach(ServiceSummary.openReports(page, accountCDN: ServerPrefs.accountCDN)) { report in
                    NavigationLink { ReportView(report: report, page: page) } label: {
                        Label {
                            Text(verbatim: report.title).lineLimit(2)
                        } icon: {
                            Image(systemName: report.isMaintenance ? "wrench.and.screwdriver" : "exclamationmark.triangle")
                                .foregroundStyle(report.isMaintenance ? Color.blue : Color.orange)
                        }
                    }
                }
            } else if model.loaded {
                Text("No se pudo leer la página de estado. Puede que TorBox la haya cambiado o que no haya conexión.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Link(destination: StatusPage.pageURL) {
                Label("Abrir página de estado", systemImage: "safari")
            }
        } header: {
            Text("Estado de TorBox")
        } footer: {
            Text("Solo cuenta lo que usa la app y el servidor de tu cuenta. Para recibir avisos por correo, en la página toca «Get updates» y marca API, Database, Public torrents, Private torrents, Web Downloads API y tu servidor (por ejemplo LATM CDN). Si no ves el botón «Subscribe», baja el zoom de Safari.")
        }
    }
}

/// Un incidente o mantención con sus actualizaciones (en inglés, como las escribe TorBox).
struct ReportView: View {
    let report: StatusPage.Report
    let page: StatusPage

    var body: some View {
        List {
            Section {
                Text(verbatim: report.title).font(.headline)
                Text(verbatim: report.isMaintenance ? L("Mantención") : L("Incidente")).foregroundStyle(.secondary)
                if let start = report.startsAt {
                    LabeledContent(L("Desde"), value: start.formatted(date: .abbreviated, time: .shortened))
                }
                if let end = report.endsAt {
                    LabeledContent(L("Hasta"), value: end.formatted(date: .abbreviated, time: .shortened))
                }
                Text(verbatim: report.resolved ? L("Resuelto") : L("En curso"))
                    .foregroundStyle(report.resolved ? Color.green : Color.orange)
            }
            let affected = page.resources.filter { report.affected.contains($0.id) }
            if !affected.isEmpty {
                Section("Afecta a") {
                    ForEach(affected) { r in Text(verbatim: r.displayName) }
                }
            }
            if !report.updates.isEmpty {
                Section("Actualizaciones") {
                    ForEach(Array(report.updates.enumerated()), id: \.offset) { _, u in
                        VStack(alignment: .leading, spacing: 3) {
                            if let when = u.published {
                                Text(verbatim: when.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Text(verbatim: u.message)
                        }
                    }
                }
            }
        }
        .navigationTitle(report.isMaintenance ? L("Mantención") : L("Incidente"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
