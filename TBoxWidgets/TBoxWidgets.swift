import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TBoxWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DownloadLiveActivity()
        LibraryWidget()
        LockWidget()
    }
}

/// Avance de las descargas al iPhone en la Dynamic Island y la pantalla de bloqueo.
/// Mientras iOS tiene la app dormida no puede mandar el porcentaje, así que la barra
/// y el tiempo restante avanzan solos según la última velocidad medida.
struct DownloadLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            LockScreenDownloadView(state: context.state.shown(stale: context.isStale), stale: context.isStale)
                .padding(16)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state.shown(stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StatusIcon(state: s).font(.title2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TrailingValue(state: s)
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: 76, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(s.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Bar(state: s)
                        DetailLine(state: s, stale: context.isStale)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                StatusIcon(state: s)
            } compactTrailing: {
                TrailingValue(state: s)
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: 44)
            } minimal: {
                if let range = s.estimate {
                    ProgressView(timerInterval: range, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        Image(systemName: "arrow.down")
                    }
                    .progressViewStyle(.circular)
                    .tint(WidgetBrand.accent)
                } else {
                    Gauge(value: s.progress) {
                        Image(systemName: "arrow.down")
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(WidgetBrand.accent)
                }
            }
        }
    }
}

extension DownloadActivityAttributes.ContentState {
    /// Si el dato es viejo (la app lleva rato sin poder avisar), se quita la estimación: la barra se queda
    /// en el último avance medido en vez de llenarse sola.
    func shown(stale: Bool) -> Self {
        guard stale else { return self }
        var copy = self
        copy.estimatedStart = nil
        copy.estimatedEnd = nil
        return copy
    }

    /// Terminó sin completarse (en pausa o con error): no lleva visto bueno ni 100 %.
    var stopped: Bool { finished && progress < 1 }
}

struct StatusIcon: View {
    let state: DownloadActivityAttributes.ContentState
    var body: some View {
        Image(systemName: state.stopped ? "pause.circle.fill" : state.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
            .foregroundStyle(WidgetBrand.accent)
    }
}

/// Tiempo restante (cuenta regresiva) si hay estimación; si no, el porcentaje.
struct TrailingValue: View {
    let state: DownloadActivityAttributes.ContentState
    var body: some View {
        Group {
            if let range = state.estimate, range.upperBound.timeIntervalSinceNow < 2 * 3600 {
                Text(timerInterval: Date.now...max(range.upperBound, Date.now), countsDown: true, showsHours: true)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(DownloadLiveActivity.percent(state.progress))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

struct Bar: View {
    let state: DownloadActivityAttributes.ContentState
    var body: some View {
        Group {
            if let range = state.estimate {
                ProgressView(timerInterval: range, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            } else {
                ProgressView(value: state.progress)
            }
        }
        .tint(WidgetBrand.accent)
    }
}

struct DetailLine: View {
    let state: DownloadActivityAttributes.ContentState
    var stale = false
    var body: some View {
        Group {
            if state.finished {
                Text("Toca para abrir T-Box")
            } else if stale {
                Text("Abre T-Box para ver el avance")
            } else if state.expected > 0, state.estimate != nil {
                // Los bytes no se pueden actualizar con la app dormida: total y velocidad.
                Text("\(ByteCountFormatter.string(fromByteCount: state.expected, countStyle: .file)) · \(ByteCountFormatter.string(fromByteCount: state.speed, countStyle: .file))/s")
            } else if state.expected > 0 {
                Text("\(ByteCountFormatter.string(fromByteCount: state.received, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: state.expected, countStyle: .file))")
            } else {
                Text("Descargando en T-Box")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
    }
}

extension DownloadLiveActivity {
    static func percent(_ p: Double) -> String {
        "\(Int((min(max(p, 0), 1) * 100).rounded()))%"
    }
}

struct LockScreenDownloadView: View {
    let state: DownloadActivityAttributes.ContentState
    var stale = false

    var body: some View {
        HStack(spacing: 14) {
            StatusIcon(state: state).font(.largeTitle)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(state.title)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    TrailingValue(state: state)
                        .font(.headline)
                        .frame(maxWidth: 76, alignment: .trailing)
                }
                Bar(state: state)
                DetailLine(state: state, stale: stale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.white)
    }
}
