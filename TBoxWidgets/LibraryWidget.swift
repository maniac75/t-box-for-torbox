import SwiftUI
import WidgetKit

/// Colores de la marca para los widgets (los mismos de la app).
enum WidgetBrand {
    static let accent = Color(red: 0.239, green: 0.796, blue: 0.510)   // #3DCB82
    static let background = Color(red: 0.03, green: 0.10, blue: 0.06)
}

/// Widget de pantalla de inicio: qué está bajando TorBox ahora y cuánto hay listo.
/// Consulta TorBox directo con la API key del llavero compartido; iOS decide cada cuánto lo actualiza.
struct LibraryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "io.github.maniac75.tbox.library", provider: LibraryProvider()) { entry in
            LibraryWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBrand.background }
        }
        .configurationDisplayName("T-Box")
        .description("Lo que TorBox está bajando ahora y lo que ya tienes listo.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LibraryLine: Hashable {
    let name: String
    let progress: Double
}

struct LibraryEntry: TimelineEntry {
    let date: Date
    /// false: el widget no pudo leer la sesión de T-Box.
    var signedIn = true
    /// true: no hubo respuesta de TorBox.
    var failed = false
    /// true: TorBox rechazó la API key; reintentar no lo arregla.
    var rejected = false
    var active: [LibraryLine] = []
    var activeCount = 0
    var ready = 0
}

struct LibraryProvider: TimelineProvider {
    func placeholder(in context: Context) -> LibraryEntry {
        LibraryEntry(date: Date(), active: [LibraryLine(name: "Big Buck Bunny", progress: 0.42)], activeCount: 1, ready: 12)
    }

    func getSnapshot(in context: Context, completion: @escaping (LibraryEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { completion(await Self.load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LibraryEntry>) -> Void) {
        Task {
            let entry = await Self.load()
            // Con algo en curso se pide refresco más seguido; iOS igual decide el momento.
            let minutes: Double = entry.activeCount > 0 ? 10 : 30
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(minutes * 60))))
        }
    }

    static func load() async -> LibraryEntry {
        guard let key = SharedKeychain.load(), !key.isEmpty else {
            return LibraryEntry(date: Date(), signedIn: false)
        }
        let api = TorBoxAPI(apiKey: key)
        var all: [Torrent] = []
        do {
            for kind in ItemKind.allCases { all += try await api.items(kind) }
        } catch APIError.http(401, _), APIError.http(403, _) {
            return LibraryEntry(date: Date(), failed: true, rejected: true)
        } catch {
            // Con una sola de las dos listas los totales serían falsos: se dice que no hubo respuesta.
            return LibraryEntry(date: Date(), failed: true)
        }
        let active = all.filter { !$0.isReady && $0.failureText == nil }
            .sorted { $0.progress > $1.progress }
        return LibraryEntry(date: Date(),
                            active: active.prefix(3).map { LibraryLine(name: $0.name, progress: min(max($0.progress, 0), 1)) },
                            activeCount: active.count,
                            ready: all.filter { $0.isReady }.count)
    }
}

struct LibraryWidgetView: View {
    let entry: LibraryEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "shippingbox.fill").foregroundStyle(WidgetBrand.accent)
                Text(verbatim: "T-Box").font(.caption.weight(.bold))
                Spacer(minLength: 0)
            }
            if !entry.signedIn {
                Spacer(minLength: 0)
                Text("Abre T-Box con tu sesión iniciada para conectar el widget.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if entry.failed {
                Spacer(minLength: 0)
                Text(entry.rejected ? "TorBox rechazó tu API key. Vuelve a iniciar sesión."
                                    : "Sin respuesta de TorBox. Se reintenta solo.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if family == .systemSmall {
                small
            } else {
                medium
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var small: some View {
        Spacer(minLength: 0)
        if entry.activeCount > 0 {
            Text(verbatim: "\(entry.activeCount)").font(.system(size: 40, weight: .bold)).monospacedDigit()
            Text("bajando en TorBox")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let first = entry.active.first {
                ProgressView(value: first.progress).tint(WidgetBrand.accent)
            }
        } else {
            Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(WidgetBrand.accent)
            Text("Nada en curso").font(.subheadline.weight(.semibold))
        }
        Text(String(format: NSLocalizedString("%d listos", comment: ""), entry.ready))
            .font(.caption2)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private var medium: some View {
        if entry.active.isEmpty {
            Spacer(minLength: 0)
            Label("Nada en curso", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
        } else {
            ForEach(entry.active, id: \.self) { line in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(verbatim: line.name).font(.caption.weight(.semibold)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: "\(Int(line.progress * 100))%").font(.caption2).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: line.progress).tint(WidgetBrand.accent)
                }
            }
            Spacer(minLength: 0)
        }
        HStack {
            if entry.activeCount > entry.active.count {
                Text(String(format: NSLocalizedString("y %d más bajando", comment: ""), entry.activeCount - entry.active.count))
            }
            Spacer(minLength: 0)
            Text(String(format: NSLocalizedString("%d listos", comment: ""), entry.ready))
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

/// Widget de pantalla de bloqueo: lo mismo en chico, como círculo, rectángulo o una línea sobre la hora.
struct LockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "io.github.maniac75.tbox.lock", provider: LibraryProvider()) { entry in
            LockWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("T-Box")
        .description("Cuánto está bajando TorBox y cuánto tienes listo.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockWidgetView: View {
    let entry: LibraryEntry
    @Environment(\.widgetFamily) private var family

    /// La sesión se leyó y TorBox respondió.
    private var hasData: Bool { entry.signedIn && !entry.failed }

    private var summary: String {
        if !entry.signedIn || entry.rejected { return NSLocalizedString("Abre T-Box", comment: "") }
        if entry.failed { return NSLocalizedString("Sin respuesta de TorBox", comment: "") }
        if entry.activeCount > 0 {
            return String(format: NSLocalizedString("%d bajando · %d listos", comment: ""), entry.activeCount, entry.ready)
        }
        return String(format: NSLocalizedString("%d listos", comment: ""), entry.ready)
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label {
                Text(verbatim: summary)
            } icon: {
                Image(systemName: "shippingbox.fill")
            }
        case .accessoryCircular:
            circular
        default:
            rectangular
        }
    }

    @ViewBuilder private var circular: some View {
        if hasData, entry.activeCount > 0, let first = entry.active.first {
            Gauge(value: first.progress) {
                Image(systemName: "arrow.down")
            } currentValueLabel: {
                Text(verbatim: "\(entry.activeCount)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: hasData ? "checkmark" : "shippingbox")
                        .font(.caption.weight(.bold))
                    if hasData {
                        Text(verbatim: "\(entry.ready)").font(.headline).monospacedDigit()
                    }
                }
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !hasData {
                Text(verbatim: "T-Box").font(.headline)
                Text(verbatim: summary).font(.caption)
            } else if let first = entry.active.first {
                Text(verbatim: first.name).font(.headline).lineLimit(1)
                ProgressView(value: first.progress)
                Text(verbatim: summary).font(.caption)
            } else {
                Text("Nada en curso").font(.headline)
                Text(verbatim: summary).font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
