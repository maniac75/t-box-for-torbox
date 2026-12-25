import SwiftUI
import AVKit

/// Elige el reproductor: el de Apple para lo que iOS abre solo, el motor propio para MKV y demás.
struct PlayerHost: View {
    let item: IdentifiedURL

    var body: some View {
        if item.engine {
            EnginePlayerView(url: item.url, title: item.title, resumeKey: item.key)
        } else {
            PlayerView(url: item.url, resumeKey: item.key)
        }
    }
}

/// Reproductor nativo: pantalla completa, PiP y AirPlay.
/// Sirve para MP4/MOV/M4V. MKV y otros contenedores van a `EnginePlayerView`.
/// Con `resumeKey`, recuerda dónde quedó el video y sigue desde ahí la próxima vez.
struct PlayerView: View {
    let url: URL
    var resumeKey: String? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            AVPlayerControllerView(url: url, resumeKey: resumeKey).ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.leading, 16)
            .padding(.top, 8)
            .accessibilityLabel(L("Cerrar"))
        }
    }
}

private struct AVPlayerControllerView: UIViewControllerRepresentable {
    let url: URL
    let resumeKey: String?

    func makeCoordinator() -> PlaybackKeeper { PlaybackKeeper() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        let player = AVPlayer(url: url)
        player.allowsExternalPlayback = true
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        if let resumeKey {
            let saved = PlaybackPositions.get(resumeKey)
            if saved > 10 { player.seek(to: CMTime(seconds: saved, preferredTimescale: 600)) }
            context.coordinator.follow(player, key: resumeKey)
        }
        player.play()
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: PlaybackKeeper) {
        coordinator.stop()
        vc.player?.pause()
    }
}

/// Guarda cada pocos segundos dónde va la reproducción.
final class PlaybackKeeper {
    private var player: AVPlayer?
    private var token: Any?
    private var key: String?

    func follow(_ player: AVPlayer, key: String) {
        self.player = player
        self.key = key
        token = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 1),
                                               queue: .main) { [weak self] time in
            self?.save(time)
        }
    }

    private func save(_ time: CMTime) {
        guard let key, let item = player?.currentItem else { return }
        let seconds = time.seconds
        guard seconds.isFinite, seconds > 0 else { return }
        let duration = item.duration.seconds
        // Casi al final se da por visto: la próxima vez parte desde el principio.
        if duration.isFinite, duration > 0, seconds > duration * 0.95 {
            PlaybackPositions.clear(key)
        } else {
            PlaybackPositions.set(key, seconds)
        }
    }

    func stop() {
        if let player {
            save(player.currentTime())
            if let token { player.removeTimeObserver(token) }
        }
        token = nil
        player = nil
    }
}
