import SwiftUI

struct TorrentRow: View {
    let torrent: Torrent
    var favorite = false
    var showKind = false
    @AppStorage("library.cleanTitles") private var cleanTitles = true
    @AppStorage("library.hideNames") private var hideNames = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ItemIcon(torrent: torrent)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if favorite {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                            .accessibilityLabel(L("Favorito"))
                    }
                    Text(cleanTitles ? CleanTitle.cached(torrent.name) : torrent.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .modifier(HiddenName(hidden: hideNames))
                }
                if let err = torrent.failureText, !torrent.isReady {
                    Text(err).font(.caption).foregroundStyle(.red).lineLimit(2)
                }
                HStack(spacing: 8) {
                    StateBadge(torrent: torrent)
                    if showKind { KindIcon(kind: torrent.kind) }
                    // El tamaño nunca se corta; si no cabe todo, primero se omite el tiempo restante.
                    Text(Fmt.bytes(torrent.size)).fixedSize()
                    if !torrent.isReady && !torrent.isExpired {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                speedText
                                etaText
                            }
                            speedText
                        }
                    }
                    Spacer(minLength: 0)
                    if torrent.airlocked {
                        Image(systemName: "lock.fill").foregroundStyle(.indigo)
                            .accessibilityLabel(L("En AirLock"))
                    }
                    if torrent.isReady && torrent.files.count > 1 {
                        Text(String(format: L("%d archivos"), torrent.files.count))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if !torrent.tags.isEmpty {
                    TagLine(tags: torrent.tags)
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var speedText: some View {
        if torrent.downloadSpeed > 0 { Text("↓ " + Fmt.speed(torrent.downloadSpeed)) }
    }

    @ViewBuilder private var etaText: some View {
        if let eta = Fmt.eta(torrent.eta) { Text("· " + eta) }
    }
}

/// Difumina un nombre cuando el usuario pidió ocultarlos; VoiceOver tampoco lo lee.
struct HiddenName: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        if hidden {
            content.blur(radius: 7).accessibilityLabel(L("Nombre oculto"))
        } else {
            content
        }
    }
}

/// Cuadro a la izquierda de cada fila: el tipo de contenido cuando está listo, o un anillo con el avance mientras baja.
struct ItemIcon: View {
    let torrent: Torrent

    var body: some View {
        let expired = torrent.isExpired
        let failed = torrent.failureText != nil && !torrent.isReady && !expired
        let tint: Color = failed ? .red : (expired ? .orange : Brand.accent)
        ZStack {
            if torrent.isReady || failed || expired {
                RoundedRectangle(cornerRadius: 10)
                    .fill(tint.opacity(0.14))
                Image(systemName: failed ? "exclamationmark.triangle" : (expired ? "clock.badge.xmark" : torrent.symbol))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
            } else {
                Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(torrent.progress, 0.02), 1)))
                    .stroke(Brand.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(verbatim: "\(Int(torrent.progress * 100))")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
            }
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

/// Etiquetas de TorBox en una línea (las que quepan).
struct TagLine: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "tag").font(.caption2).foregroundStyle(.secondary)
            ForEach(tags.prefix(3), id: \.self) { tag in
                Text(tag)
                    .font(.caption2)
                    .lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
            }
            if tags.count > 3 {
                Text(verbatim: "+\(tags.count - 3)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct StateBadge: View {
    let torrent: Torrent

    var body: some View {
        let ready = torrent.isReady
        let expired = torrent.isExpired
        let failed = torrent.failureText != nil && !ready && !expired
        let stalled = torrent.downloadState.lowercased().hasPrefix("stalled")
        let color: Color = ready ? Brand.accent : (expired ? .orange : (failed ? .red : (stalled ? .orange : .blue)))
        Text(ready ? L("Listo") : (expired ? L("Vencido") : (failed ? L("Error") : Fmt.state(torrent.downloadState))))
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
