import SwiftUI
import Charts

/// Cuenta › Uso de la cuenta: lo que hay hoy en la biblioteca y los totales que lleva TorBox.
struct UsageView: View {
    @EnvironmentObject private var state: AppState

    private var torrentBytes: Int64 { state.torrents.reduce(0) { $0 + $1.size } }
    private var webBytes: Int64 { state.webDownloads.reduce(0) { $0 + $1.size } }
    @State private var subscriptions: [Subscription] = []
    @State private var payments: [Payment] = []
    @State private var stats: UserStats?

    var body: some View {
        Form {
            Section {
                LabeledContent("Torrents", value: line(count: state.torrents.count, bytes: torrentBytes))
                LabeledContent("Descargas web", value: line(count: state.webDownloads.count, bytes: webBytes))
                LabeledContent("Total", value: Fmt.bytes(torrentBytes + webBytes))
                if let limit = state.user?.slotLimit {
                    LabeledContent("Cupos de descarga en uso",
                                   value: String(format: L("%d de %d"), min(state.activeInTorBox.count, limit), limit))
                }
            } header: {
                Text("En tu biblioteca ahora")
            } footer: {
                Text("Lo que suman los elementos que tienes hoy en TorBox.")
            }

            if let user = state.user, user.totalBytesDownloaded != nil || user.torrentsDownloaded != nil {
                Section {
                    if let b = user.totalBytesDownloaded { LabeledContent("Descargado", value: Fmt.bytes(b)) }
                    if let b = user.totalBytesUploaded { LabeledContent("Subido", value: Fmt.bytes(b)) }
                    if let n = user.torrentsDownloaded { LabeledContent("Torrents agregados", value: "\(n)") }
                    if let n = user.webDownloadsDownloaded { LabeledContent("Descargas web agregadas", value: "\(n)") }
                    if let n = user.usenetDownloadsDownloaded, n > 0 { LabeledContent("Usenet", value: "\(n)") }
                    if let created = user.createdAt, let date = AccountDates.date(created) {
                        LabeledContent("Cuenta creada", value: date.formatted(date: .abbreviated, time: .omitted))
                    }
                } header: {
                    Text("Desde que creaste la cuenta")
                } footer: {
                    Text("Totales que lleva TorBox. «Descargado» y «Subido» es lo que TorBox bajó y compartió por ti, no lo que bajaste al iPhone.")
                }
            }

            if let stats, !stats.days.isEmpty {
                Section {
                    Chart(stats.days) { day in
                        BarMark(x: .value("Día", day.date, unit: .day),
                                y: .value("GB", Double(day.bytes) / 1_000_000_000))
                            .foregroundStyle(Brand.accent)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let gb = value.as(Double.self) { Text(verbatim: "\(Int(gb)) GB") }
                            }
                        }
                    }
                    .frame(height: 160)
                    .padding(.vertical, 4)
                    .accessibilityLabel(Text("Lo que TorBox bajó cada día de los últimos 30 días"))
                    LabeledContent("Total del período", value: Fmt.bytes(stats.periodTotal))
                    if let top = stats.busiest {
                        LabeledContent("Día con más descargas",
                                       value: top.date.formatted(.dateTime.day().month(.abbreviated)) + " · " + Fmt.bytes(top.bytes))
                    }
                    if let ratio = stats.ratio {
                        LabeledContent("Proporción subido / bajado", value: ratio.formatted(.number.precision(.fractionLength(2))))
                    }
                    if let used = stats.airlockUsed, let limit = stats.airlockLimit, limit > 0 {
                        LabeledContent("AirLock", value: String(format: L("%@ de %@"), Fmt.bytes(used), Fmt.bytes(limit)))
                    }
                } header: {
                    Text("Últimos 30 días")
                } footer: {
                    Text("Lo que TorBox bajó para ti cada día. TorBox guarda este detalle solo por 30 días.")
                }
            }

            Section("Suscripción") {
                LabeledContent("Plan", value: state.user?.planName ?? "—")
                if let exp = state.user?.premiumExpiresAt, let date = AccountDates.date(exp) {
                    LabeledContent("Vence", value: date.formatted(date: .abbreviated, time: .omitted))
                    if let days = AccountDates.daysLeft(until: date) {
                        LabeledContent("Quedan", value: String(format: L("%d días"), days))
                    }
                }
                ForEach(subscriptions) { sub in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.planName).font(.subheadline)
                        Text(Billing.gatewayName(sub.gateway) + " · " + (sub.isActive ? L("Activa") : L("Inactiva")))
                            .font(.caption).foregroundStyle(sub.isActive ? Brand.accent : .secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            if !payments.isEmpty {
                Section {
                    ForEach(payments) { pay in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Billing.gatewayName(pay.type)).font(.subheadline)
                                if let at = pay.at, let date = AccountDates.date(at) {
                                    Text(date.formatted(date: .abbreviated, time: .omitted))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(pay.amount > 0 ? pay.amount.formatted(.currency(code: "USD")) : L("Gratis"))
                                .font(.subheadline.monospacedDigit())
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("Pagos")
                } footer: {
                    Text("Lo que TorBox tiene registrado, en dólares. Para cambiar o cancelar tu plan, entra a torbox.app.")
                }
            }
        }
        .navigationTitle("Uso de la cuenta")
        .navigationBarTitleDisplayMode(.inline)
        .task { await state.reloadUser() }
        .task {
            #if DEBUG
            if Demo.isOn { subscriptions = Demo.subscriptions; payments = Demo.payments; return }
            #endif
            subscriptions = (try? await state.api.subscriptions()) ?? []
            payments = (try? await state.api.payments()) ?? []
        }
        .task {
            #if DEBUG
            if Demo.isOn { stats = Demo.stats; return }
            #endif
            stats = try? await state.api.userStats()
        }
        .refreshable {
            await state.reloadUser()
            await state.refresh()
        }
    }

    /// "12 · 3,4 GB"
    private func line(count: Int, bytes: Int64) -> String {
        count == 0 ? "0" : "\(count) · " + Fmt.bytes(bytes)
    }
}
