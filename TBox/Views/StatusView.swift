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

/// La línea de Cuenta: un punto de color y una frase. Al tocarla, el detalle.
struct StatusLine: View {
    @ObservedObject var model: ServiceStatusModel

    var body: some View {
        NavigationLink { StatusView(model: model) } label: {
            HStack(spacing: 10) {
                if model.loaded {
                    StatusDot(color: model.summary.level.color)
                } else {
                    ProgressView().controlSize(.small)
                }
                Text(verbatim: model.loaded ? model.summary.text : L("Revisando el estado de TorBox…"))
                    .lineLimit(2)
            }
        }
    }
}

/// Todo lo de status.torbox.app, dentro de la app.
struct StatusView: View {
    @ObservedObject var model: ServiceStatusModel
    @State private var showAllOK = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    StatusDot(color: model.summary.level.color)
                    Text(verbatim: model.summary.text).font(.headline)
                }
                if let at = model.checkedAt {
                    Text(String(format: L("Revisado %@"), at.formatted(date: .omitted, time: .shortened)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Según la página de estado de TorBox. Solo cuenta lo que usa la app y el servidor de tu cuenta; el resto aparece abajo.")
            }

            if let page = model.page {
                let open = page.reports.filter { !$0.resolved }
                if !open.isEmpty {
                    Section("En curso") {
                        ForEach(open) { report in reportLink(report, page: page) }
                    }
                }

                let problems = page.resources.filter { $0.status.severity >= StatusLevel.maintenance.severity }
                if !problems.isEmpty {
                    Section("Con problemas o en mantención") {
                        ForEach(problems.sorted { $0.status.severity > $1.status.severity }) { r in
                            resourceRow(r, page: page)
                        }
                    }
                }

                Section {
                    DisclosureGroup(isExpanded: $showAllOK) {
                        ForEach(page.sections) { section in
                            Text(verbatim: section.displayName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.top, 6)
                            ForEach(section.resources) { r in resourceRow(r, page: page) }
                        }
                    } label: {
                        Text(problems.isEmpty ? L("Todos los servicios") : L("Todos los servicios, incluidos los que funcionan"))
                    }
                } footer: {
                    Text("Las barras son los últimos 90 días: verde funcionó, naranjo con problemas, rojo caído, azul mantención.")
                }

                let recent = page.reports.filter(\.resolved).prefix(10)
                if !recent.isEmpty {
                    Section("Incidentes recientes") {
                        ForEach(Array(recent)) { report in reportLink(report, page: page) }
                    }
                }
            } else if model.loaded {
                Section {
                    Text("No se pudo leer la página de estado. Puede que TorBox la haya cambiado o que no haya conexión.")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Link(destination: StatusPage.pageURL) {
                    Label("Recibir avisos al instante", systemImage: "bell.badge")
                }
                Link(destination: StatusPage.pageURL) {
                    Label("Abrir página de estado", systemImage: "safari")
                }
            } footer: {
                Text("En la página toca «Subscribe» y elige «Subscribe to specific components»: API, Public torrents, Private torrents, Web Downloads API y tu servidor (por ejemplo LATM CDN). TorBox te avisa por correo apenas pasa algo, sin depender de esta app.")
            }
        }
        .navigationTitle("Estado del servicio")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh(force: true) }
        .task { await model.refresh() }
    }

    private func resourceRow(_ r: StatusPage.Resource, page: StatusPage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                StatusDot(level: r.status)
                Text(verbatim: r.displayName)
                if let code = r.cdnCode, code == ServerPrefs.accountCDN {
                    Text("Tu servidor").font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                }
                Spacer()
                Text(verbatim: r.status.label).font(.caption).foregroundStyle(r.status.color)
            }
            HStack(spacing: 8) {
                HistoryStrip(days: r.history)
                if let a = r.availability {
                    Text(verbatim: (a * 100).formatted(.number.precision(.fractionLength(2))) + " %")
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func reportLink(_ report: StatusPage.Report, page: StatusPage) -> some View {
        NavigationLink { ReportView(report: report, page: page) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: report.isMaintenance ? "wrench.and.screwdriver" : "exclamationmark.triangle")
                        .foregroundStyle(report.resolved ? Color.secondary : (report.isMaintenance ? Color.blue : Color.orange))
                    Text(verbatim: report.title).lineLimit(2)
                }
                if let start = report.startsAt {
                    Text(verbatim: start.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Las barritas de 90 días de la página de estado.
struct HistoryStrip: View {
    let days: [StatusPage.Day]

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Array(days.suffix(90).enumerated()), id: \.offset) { _, day in
                RoundedRectangle(cornerRadius: 0.5)
                    .fill(day.status.color.opacity(day.status == .operational ? 0.55 : 1))
                    .frame(width: 2, height: 12)
            }
        }
        .accessibilityHidden(true)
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
