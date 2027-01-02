import SwiftUI
import AVKit
import AetherEngine

/// El motor de video propio (AetherEngine): lee con FFmpeg lo que el reproductor de Apple no abre
/// (MKV, AVI, DTS, TrueHD…) y lo muestra con el mismo reproductor del sistema.
/// Uno solo para toda la app, como pide el motor.
@MainActor
enum EnginePlayer {
    static let shared: AetherEngine? = {
        do {
            let engine = try AetherEngine()
            // Aquí no hay AVPlayerViewController, así que nadie más activa el audio al reproducir.
            engine.nativeAudioSessionActivationEnabled = true
            return engine
        } catch {
            Diagnostics.log("PLAYER engine did not start: \(error.localizedDescription)")
            return nil
        }
    }()
}

/// Reproductor para MKV y otros formatos que iOS no abre. Controles propios: el motor no trae ninguno.
struct EnginePlayerView: View {
    let url: URL
    let title: String
    var resumeKey: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var phase: PlaybackPhase = .loading
    @State private var time: Double = 0
    @State private var sourceTime: Double = 0
    @State private var duration: Double = 0
    @State private var audioTracks: [TrackInfo] = []
    @State private var subtitleTracks: [TrackInfo] = []
    @State private var activeAudio: Int?
    @State private var activeSubtitle: Int?
    @State private var cues: [SubtitleCue] = []
    @State private var showControls = true
    @State private var scrubbing: Double?
    @State private var failure: String?
    @State private var lastSaved: Double = 0
    @State private var hideTask: Task<Void, Never>?
    @State private var pip: PictureInPictureSession?
    @State private var pipPossible = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let engine = EnginePlayer.shared {
                AetherPlayerSurface(engine: engine)
                    .ignoresSafeArea()
                    .onReceive(engine.$playbackPhase) { new in
                        phase = new
                        if case .error(let text) = new {
                            if failure != text { Diagnostics.log("PLAYER engine failed: \(text)") }
                            failure = text
                        }
                    }
                    .onReceive(engine.$duration) { duration = $0 }
                    .onReceive(engine.$audioTracks) { audioTracks = $0 }
                    .onReceive(engine.$subtitleTracks) { subtitleTracks = $0 }
                    .onReceive(engine.$activeAudioTrackIndex) { activeAudio = $0 }
                    .onReceive(engine.$activeSubtitleTrackIndex) { activeSubtitle = $0 }
                    .onReceive(engine.$subtitleCues) { cues = $0 }
                    .onReceive(engine.clock.$currentTime) { tick($0) }
                    .onReceive(engine.clock.$sourceTime) { sourceTime = $0 }
                Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                    .onTapGesture { toggleControls() }
                if isBusy, failure == nil { ProgressView().tint(.white).controlSize(.large) }
                if showControls || failure != nil { controls(engine) }
                // Encima de los controles, para que su sombra no apague el texto.
                subtitles
            } else {
                message(L("No se pudo iniciar el reproductor."))
                // Sin motor no hay controles: la salida va aparte.
                round("xmark", L("Cerrar")) { dismiss() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!showControls)
        .task { await start() }
        .onDisappear { close() }
    }

    // MARK: Subtítulos

    private var visibleCues: [SubtitleCue] {
        cues.filter { $0.startTime <= sourceTime && sourceTime < $0.endTime }
    }

    private var subtitles: some View {
        GeometryReader { geo in
            VStack(spacing: 4) {
                Spacer()
                ForEach(visibleCues) { cue in
                    switch cue.body {
                    case .text(let text):
                        subtitleText(text)
                    case .richText(let runs):
                        subtitleText(runs.map(\.text).joined())
                    case .image(let image):
                        Image(decorative: image.cgImage, scale: 1)
                            .resizable().scaledToFit()
                            .frame(maxWidth: geo.size.width * 0.8, maxHeight: geo.size.height * 0.25)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, showControls ? 110 : 28)
            .padding(.horizontal, 24)
        }
        .allowsHitTesting(false)
    }

    private func subtitleText(_ text: String) -> some View {
        Text(verbatim: text.trimmingCharacters(in: .whitespacesAndNewlines))
            .font(.title3.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 2, x: 0, y: 1)
            .shadow(color: .black.opacity(0.8), radius: 4)
    }

    // MARK: Controles

    private var isBusy: Bool {
        switch phase {
        case .loading, .seeking, .rebuffering, .stalled: return true
        default: return false
        }
    }

    private var isPlaying: Bool {
        if case .playing = phase { return true }
        return false
    }

    private var isEnded: Bool {
        if case .ended = phase { return true }
        return false
    }

    private func controls(_ engine: AetherEngine) -> some View {
        VStack {
            HStack(spacing: 14) {
                round("xmark", L("Cerrar")) { dismiss() }
                Text(verbatim: title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if pipPossible { round("pip.enter", L("Imagen flotante")) { pip?.start() } }
                RoutePicker().frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
                    .accessibilityLabel(Text("AirPlay"))
                tracksMenu(engine)
            }
            Spacer()
            if let failure {
                message(failure)
            } else {
                HStack(spacing: 44) {
                    big("gobackward.10", L("Retroceder 10 segundos")) { jump(-10, engine) }
                    big(isEnded ? "arrow.counterclockwise" : isPlaying ? "pause.fill" : "play.fill",
                        isEnded ? L("Ver de nuevo") : isPlaying ? L("Pausar") : L("Reproducir"), size: 44) {
                        // Al terminar, el motor no vuelve a partir solo: hay que cargar de nuevo.
                        if isEnded { Task { await load(from: 0) } } else { engine.togglePlayPause() }
                        scheduleHide()
                    }
                    big("goforward.30", L("Avanzar 30 segundos")) { jump(30, engine) }
                }
            }
            Spacer()
            if failure == nil, duration > 0 {
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { scrubbing ?? min(time, duration) },
                                          set: { scrubbing = $0 }),
                           in: 0...duration) { editing in
                        if editing { hideTask?.cancel(); return }
                        guard let target = scrubbing else { return }
                        Task {
                            await engine.seek(to: target)
                            scrubbing = nil
                            scheduleHide()
                        }
                    }
                    .tint(Brand.accent)
                    HStack {
                        Text(verbatim: clock(scrubbing ?? time))
                        Spacer()
                        Text(verbatim: clock(duration))
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(LinearGradient(colors: [.black.opacity(0.55), .clear, .clear, .black.opacity(0.6)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false))
    }

    private func tracksMenu(_ engine: AetherEngine) -> some View {
        Menu {
            if audioTracks.count > 1 {
                Section("Audio") {
                    ForEach(audioTracks) { track in
                        Button { engine.selectAudioTrack(index: track.id) } label: {
                            trackRow(EngineTrackLabel.text(track), selected: track.id == activeAudio)
                        }
                    }
                }
            }
            Section("Subtítulos") {
                Button { engine.clearSubtitle() } label: {
                    trackRow(L("Ninguno"), selected: activeSubtitle == nil)
                }
                ForEach(subtitleTracks) { track in
                    Button { engine.selectSubtitleTrack(index: track.id) } label: {
                        trackRow(EngineTrackLabel.text(track), selected: track.id == activeSubtitle)
                    }
                }
            }
        } label: {
            Image(systemName: "captions.bubble").font(.headline).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(Text("Audio y subtítulos"))
    }

    @ViewBuilder private func trackRow(_ text: String, selected: Bool) -> some View {
        if selected { Label(text, systemImage: "checkmark") } else { Text(verbatim: text) }
    }

    private func round(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.headline).foregroundStyle(.white)
                .frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }

    private func big(_ icon: String, _ label: String, size: CGFloat = 30, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 64, height: 64).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func message(_ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(.orange)
            Text(verbatim: text).multilineTextAlignment(.center).foregroundStyle(.white)
            Text("Prueba abrirlo en Infuse, VLC, VidHub u Outplayer.").font(.footnote).foregroundStyle(.white.opacity(0.7))
        }
        .padding(24)
    }

    // MARK: Acciones

    private func start() async {
        guard let engine = EnginePlayer.shared else { return }
        let session = PictureInPictureSession(engine: engine)
        session.canStartAutomaticallyFromInline = true
        session.onRestoreUserInterface = { done in done(true) }
        pip = session
        await load(from: resumeKey.map(PlaybackPositions.get) ?? 0)
        for await possible in session.$isPossible.values { pipPossible = possible }
    }

    private func load(from saved: Double) async {
        guard let engine = EnginePlayer.shared else { return }
        failure = nil
        do {
            _ = try await engine.load(url: url, startPosition: saved > 10 ? saved : nil,
                                      options: LoadOptions(preferredAudioLanguages: EngineTrackLabel.preferredLanguages))
            scheduleHide()
        } catch is CancellationError {
        } catch {
            if failure != error.localizedDescription {
                Diagnostics.log("PLAYER engine could not open the video: \(error.localizedDescription)")
            }
            failure = error.localizedDescription
        }
    }

    private func close() {
        hideTask?.cancel()
        save(time, force: true)
        pip?.stop()
        EnginePlayer.shared?.stop()
    }

    private func tick(_ seconds: Double) {
        time = seconds
        save(seconds, force: false)
    }

    /// Guarda cada pocos segundos dónde va, igual que el reproductor de MP4.
    private func save(_ seconds: Double, force: Bool) {
        guard let resumeKey, seconds.isFinite, seconds > 0 else { return }
        guard force || abs(seconds - lastSaved) >= 5 else { return }
        lastSaved = seconds
        if duration > 0, seconds > duration * 0.95 {
            PlaybackPositions.clear(resumeKey)
        } else {
            PlaybackPositions.set(resumeKey, seconds)
        }
    }

    private func jump(_ delta: Double, _ engine: AetherEngine) {
        guard !isEnded else { return }
        let target = max(0, duration > 0 ? min(time + delta, duration - 1) : time + delta)
        Task { await engine.seek(to: target) }
        scheduleHide()
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, isPlaying, scrubbing == nil else { return }
            withAnimation(.easeInOut(duration: 0.2)) { showControls = false }
        }
    }

    private func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension EngineTrackLabel {
    static func text(_ track: TrackInfo) -> String {
        text(name: track.name, language: track.language, codec: track.codec, channels: track.channels)
    }
}

/// El botón de AirPlay del sistema.
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(Brand.accent)
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
